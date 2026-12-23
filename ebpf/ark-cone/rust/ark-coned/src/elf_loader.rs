// SPDX-License-Identifier: GPL-2.0-only
//! Minimal zero-BTF ELF64 relocatable eBPF loader for `ark_cone_tc.slim.bpf.o`.

use crate::bpf_sys::{
    bpf_map_create, bpf_prog_load_sched_cls, Fd, BPF_TCX_EGRESS, BPF_TCX_INGRESS,
};
use alloc::format;
use alloc::string::String;
use alloc::vec::Vec;

const SHT_SYMTAB: u32 = 2;
const SHT_REL: u32 = 9;
const R_BPF_64_64: u32 = 1;
const BPF_LD_IMM64: u8 = 0x18;
const BPF_PSEUDO_MAP_FD: u8 = 1;

pub struct LoadedConeBpf {
    pub prog_in_fd: Fd,
    pub prog_eg_fd: Fd,
    pub cfg_map_fd: Fd,
    pub port_table_fd: Fd,
    pub int_map_fd: Fd,
    pub peers_map_fd: Fd,
    pub scanner_map_fd: Fd,
    pub frag_map_fd: Fd,
    pub stats_map_fd: Fd,
    pub insn_in: usize,
    pub insn_eg: usize,
}

#[derive(Clone, Copy)]
struct SectionHdr {
    name_off: usize,
    sh_type: u32,
    sh_offset: usize,
    sh_size: usize,
    sh_link: usize,
    sh_info: usize,
    sh_entsize: usize,
}

struct SymEntry {
    name: String,
    st_shndx: u16,
    st_value: usize,
}

struct ParsedElf<'a> {
    elf: &'a [u8],
    sections: Vec<SectionHdr>,
    tc_in_idx: usize,
    tc_eg_idx: usize,
    maps_idx: usize,
    license: String,
    symbols: Vec<SymEntry>,
}

fn read_u16(buf: &[u8], off: usize) -> Result<u16, String> {
    let s = buf.get(off..off + 2).ok_or_else(|| String::from("ELF eof u16"))?;
    Ok(u16::from_le_bytes([s[0], s[1]]))
}

fn read_u32(buf: &[u8], off: usize) -> Result<u32, String> {
    let s = buf.get(off..off + 4).ok_or_else(|| String::from("ELF eof u32"))?;
    Ok(u32::from_le_bytes([s[0], s[1], s[2], s[3]]))
}

fn read_u64(buf: &[u8], off: usize) -> Result<u64, String> {
    let s = buf.get(off..off + 8).ok_or_else(|| String::from("ELF eof u64"))?;
    let mut a = [0u8; 8];
    a.copy_from_slice(s);
    Ok(u64::from_le_bytes(a))
}

fn read_cstr(table: &[u8], off: usize) -> String {
    if off >= table.len() {
        return String::new();
    }
    let rem = &table[off..];
    let end = rem.iter().position(|&b| b == 0).unwrap_or(rem.len());
    String::from_utf8_lossy(&rem[..end]).into_owned()
}

fn take_named_map(maps: &mut Vec<(String, Fd)>, target: &str) -> Result<Fd, String> {
    if let Some(pos) = maps.iter().position(|(n, _)| n == target) {
        Ok(maps.swap_remove(pos).1)
    } else {
        Err(format!("missing BPF map '{target}'"))
    }
}

fn parse_bpf_elf(elf: &[u8]) -> Result<ParsedElf<'_>, String> {
    if elf.len() < 64 || &elf[0..4] != b"\x7fELF" || elf[4] != 2 || elf[5] != 1 {
        return Err(String::from("expected 64-bit little-endian ELF"));
    }

    let e_shoff = read_u64(elf, 40)? as usize;
    let e_shentsize = read_u16(elf, 58)? as usize;
    let e_shnum = read_u16(elf, 60)? as usize;
    let e_shstrndx = read_u16(elf, 62)? as usize;

    if e_shentsize < 64 || e_shnum == 0 || e_shstrndx >= e_shnum {
        return Err(String::from("malformed ELF section table"));
    }

    let mut sections = Vec::with_capacity(e_shnum);
    for i in 0..e_shnum {
        let base = e_shoff + i * e_shentsize;
        sections.push(SectionHdr {
            name_off: read_u32(elf, base)? as usize,
            sh_type: read_u32(elf, base + 4)?,
            sh_offset: read_u64(elf, base + 24)? as usize,
            sh_size: read_u64(elf, base + 32)? as usize,
            sh_link: read_u32(elf, base + 40)? as usize,
            sh_info: read_u32(elf, base + 44)? as usize,
            sh_entsize: read_u64(elf, base + 56)? as usize,
        });
    }

    let shstr = sections[e_shstrndx];
    let shstr_bytes = elf
        .get(shstr.sh_offset..shstr.sh_offset + shstr.sh_size)
        .ok_or_else(|| String::from("invalid shstrtab"))?;

    let mut tc_in_idx = None;
    let mut tc_eg_idx = None;
    let mut maps_idx = None;
    let mut lic_idx = None;
    let mut symtab_idx = None;

    for (idx, sh) in sections.iter().enumerate() {
        let name = read_cstr(shstr_bytes, sh.name_off);
        match name.as_str() {
            "tc_in" => tc_in_idx = Some(idx),
            "tc_eg" => tc_eg_idx = Some(idx),
            "maps" => maps_idx = Some(idx),
            "license" => lic_idx = Some(idx),
            _ => {}
        }
        if sh.sh_type == SHT_SYMTAB {
            symtab_idx = Some(idx);
        }
    }

    let tc_in_idx = tc_in_idx.ok_or_else(|| String::from("missing SEC(\"tc_in\")"))?;
    let tc_eg_idx = tc_eg_idx.ok_or_else(|| String::from("missing SEC(\"tc_eg\")"))?;
    let maps_idx = maps_idx.ok_or_else(|| String::from("missing SEC(\"maps\")"))?;
    let symtab_idx = symtab_idx.ok_or_else(|| String::from("missing .symtab"))?;

    let license = if let Some(li) = lic_idx {
        let sh = sections[li];
        let b = elf
            .get(sh.sh_offset..sh.sh_offset + sh.sh_size)
            .ok_or_else(|| String::from("invalid license"))?;
        read_cstr(b, 0)
    } else {
        String::from("GPL")
    };

    let sym_sh = sections[symtab_idx];
    if sym_sh.sh_link >= sections.len() || sym_sh.sh_entsize < 24 {
        return Err(String::from("invalid .symtab"));
    }
    let str_sh = sections[sym_sh.sh_link];
    let str_bytes = elf
        .get(str_sh.sh_offset..str_sh.sh_offset + str_sh.sh_size)
        .ok_or_else(|| String::from("invalid .strtab"))?;
    let sym_count = sym_sh.sh_size / sym_sh.sh_entsize;

    let mut symbols = Vec::with_capacity(sym_count);
    for i in 0..sym_count {
        let base = sym_sh.sh_offset + i * sym_sh.sh_entsize;
        let st_name = read_u32(elf, base)? as usize;
        let st_shndx = read_u16(elf, base + 6)?;
        let st_value = read_u64(elf, base + 8)? as usize;
        symbols.push(SymEntry {
            name: read_cstr(str_bytes, st_name),
            st_shndx,
            st_value,
        });
    }

    Ok(ParsedElf {
        elf,
        sections,
        tc_in_idx,
        tc_eg_idx,
        maps_idx,
        license,
        symbols,
    })
}

fn relocate_and_load(
    parsed: &ParsedElf<'_>,
    sec_idx: usize,
    prog_name: &str,
    attach_type: u32,
    map_by_sym: &[(usize, i32)],
) -> Result<(Fd, usize, String), String> {
    let sh = parsed.sections[sec_idx];
    let mut insns = parsed
        .elf
        .get(sh.sh_offset..sh.sh_offset + sh.sh_size)
        .ok_or_else(|| format!("invalid section for {prog_name}"))?
        .to_vec();

    for rsh in &parsed.sections {
        if rsh.sh_type == SHT_REL && rsh.sh_info == sec_idx {
            let entsz = rsh.sh_entsize.max(16);
            let nrel = rsh.sh_size / entsz;
            for r in 0..nrel {
                let base = rsh.sh_offset + r * entsz;
                let r_offset = read_u64(parsed.elf, base)? as usize;
                let r_info = read_u64(parsed.elf, base + 8)?;
                let r_type = (r_info & 0xffff_ffff) as u32;
                let r_sym = (r_info >> 32) as usize;

                if r_type != R_BPF_64_64 {
                    return Err(String::from("unsupported BPF reloc"));
                }
                let map_fd = map_by_sym
                    .iter()
                    .find(|(idx, _)| *idx == r_sym)
                    .map(|(_, fd)| *fd)
                    .ok_or_else(|| String::from("reloc symbol is not a map"))?;

                if r_offset + 16 > insns.len() || insns[r_offset] != BPF_LD_IMM64 {
                    return Err(String::from("invalid LD_IMM64 reloc"));
                }
                insns[r_offset + 1] = (insns[r_offset + 1] & 0x0f) | (BPF_PSEUDO_MAP_FD << 4);
                insns[r_offset + 4..r_offset + 8].copy_from_slice(&map_fd.to_le_bytes());
                insns[r_offset + 12..r_offset + 16].copy_from_slice(&0i32.to_le_bytes());
            }
        }
    }

    let (fd, log) = match bpf_prog_load_sched_cls(&insns, &parsed.license, prog_name, attach_type) {
        Ok(res) => res,
        Err(_) => bpf_prog_load_sched_cls(&insns, &parsed.license, prog_name, 0)?,
    };
    Ok((fd, insns.len() / 8, log))
}

pub fn load_ark_cone_elf(elf: &[u8]) -> Result<LoadedConeBpf, String> {
    let parsed = parse_bpf_elf(elf)?;
    let maps_sh = parsed.sections[parsed.maps_idx];
    let maps_bytes = parsed
        .elf
        .get(maps_sh.sh_offset..maps_sh.sh_offset + maps_sh.sh_size)
        .ok_or_else(|| String::from("invalid maps section"))?;

    let mut map_by_sym: Vec<(usize, i32)> = Vec::with_capacity(8);
    let mut named_maps: Vec<(String, Fd)> = Vec::with_capacity(8);

    for (sym_i, sym) in parsed.symbols.iter().enumerate() {
        if sym.st_shndx as usize == parsed.maps_idx && !sym.name.is_empty() {
            if sym.st_value + 20 > maps_bytes.len() {
                return Err(String::from("map descriptor out of bounds"));
            }
            let mtype = read_u32(maps_bytes, sym.st_value)?;
            let ksize = read_u32(maps_bytes, sym.st_value + 4)?;
            let vsize = read_u32(maps_bytes, sym.st_value + 8)?;
            let max_el = read_u32(maps_bytes, sym.st_value + 12)?;
            let mflags = read_u32(maps_bytes, sym.st_value + 16)?;

            let fd = bpf_map_create(mtype, ksize, vsize, max_el, mflags, &sym.name)?;
            map_by_sym.push((sym_i, fd.raw()));
            named_maps.push((sym.name.clone(), fd));
        }
    }

    let (prog_in_fd, insn_in, _log_in) = relocate_and_load(
        &parsed,
        parsed.tc_in_idx,
        "ark_cone_in",
        BPF_TCX_INGRESS,
        &map_by_sym,
    )?;
    let (prog_eg_fd, insn_eg, _log_eg) = relocate_and_load(
        &parsed,
        parsed.tc_eg_idx,
        "ark_cone_eg",
        BPF_TCX_EGRESS,
        &map_by_sym,
    )?;

    Ok(LoadedConeBpf {
        prog_in_fd,
        prog_eg_fd,
        cfg_map_fd: take_named_map(&mut named_maps, "ark_cone_cfg_map")?,
        port_table_fd: take_named_map(&mut named_maps, "ark_port_table")?,
        int_map_fd: take_named_map(&mut named_maps, "ark_int_map")?,
        peers_map_fd: take_named_map(&mut named_maps, "ark_outbound_peers_map")?,
        scanner_map_fd: take_named_map(&mut named_maps, "ark_scanner_map")?,
        frag_map_fd: take_named_map(&mut named_maps, "ark_frag_map")?,
        stats_map_fd: take_named_map(&mut named_maps, "ark_cone_stats_map")?,
        insn_in,
        insn_eg,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reject_invalid_elf() {
        assert!(parse_bpf_elf(b"not an elf").is_err());
        assert!(parse_bpf_elf(&[]).is_err());
    }
}
