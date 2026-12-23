// SPDX-License-Identifier: GPL-2.0-only
//! Minimal, bounds-checked `#![no_std]` ELF64 eBPF relocatable loader & live `reload-prog` binder.

use crate::bpf_sys::{
    bpf_map_create, bpf_prog_load_sched_cls, Fd, BPF_MAP_TYPE_LRU_HASH, BPF_TCX_EGRESS,
};
use alloc::format;
use alloc::string::String;
use alloc::vec::Vec;

const SHT_SYMTAB: u32 = 2;
const SHT_REL: u32 = 9;
const R_BPF_64_64: u32 = 1;
const BPF_LD_IMM64: u8 = 0x18;
const BPF_PSEUDO_MAP_FD: u8 = 1;

pub struct LoadedArkBpf {
    pub prog_fd: Fd,
    pub cfg_map_fd: Fd,
    pub state_map_fd: Fd,
    pub flow_map_fd: Fd,
    pub swarm_map_fd: Fd,
    pub stats_map_fd: Fd,
    pub insn_count: usize,
    pub verifier_log: String,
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
    tc_idx: usize,
    maps_idx: usize,
    license: String,
    symbols: Vec<SymEntry>,
}

fn read_u16(buf: &[u8], off: usize) -> Result<u16, String> {
    let slice = buf.get(off..off + 2).ok_or_else(|| String::from("ELF eof u16"))?;
    Ok(u16::from_le_bytes([slice[0], slice[1]]))
}

fn read_u32(buf: &[u8], off: usize) -> Result<u32, String> {
    let slice = buf.get(off..off + 4).ok_or_else(|| String::from("ELF eof u32"))?;
    Ok(u32::from_le_bytes([slice[0], slice[1], slice[2], slice[3]]))
}

fn read_u64(buf: &[u8], off: usize) -> Result<u64, String> {
    let slice = buf.get(off..off + 8).ok_or_else(|| String::from("ELF eof u64"))?;
    let mut a = [0u8; 8];
    a.copy_from_slice(slice);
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

    let mut tc_idx = None;
    let mut maps_idx = None;
    let mut lic_idx = None;
    let mut symtab_idx = None;

    for (idx, sh) in sections.iter().enumerate() {
        let name = read_cstr(shstr_bytes, sh.name_off);
        match name.as_str() {
            "tc" => tc_idx = Some(idx),
            "maps" => maps_idx = Some(idx),
            "license" => lic_idx = Some(idx),
            _ => {}
        }
        if sh.sh_type == SHT_SYMTAB {
            symtab_idx = Some(idx);
        }
    }

    let tc_idx = tc_idx.ok_or_else(|| String::from("missing SEC(\"tc\")"))?;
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
        tc_idx,
        maps_idx,
        license,
        symbols,
    })
}

fn relocate_and_load(
    parsed: &ParsedElf<'_>,
    map_by_sym: &[(usize, i32)],
) -> Result<(Fd, usize, String), String> {
    let tc_sh = parsed.sections[parsed.tc_idx];
    let mut tc_insns = parsed
        .elf
        .get(tc_sh.sh_offset..tc_sh.sh_offset + tc_sh.sh_size)
        .ok_or_else(|| String::from("invalid tc section"))?
        .to_vec();

    for sh in &parsed.sections {
        if sh.sh_type == SHT_REL && sh.sh_info == parsed.tc_idx {
            let entsz = sh.sh_entsize.max(16);
            let nrel = sh.sh_size / entsz;
            for r in 0..nrel {
                let base = sh.sh_offset + r * entsz;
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

                if r_offset + 16 > tc_insns.len() || tc_insns[r_offset] != BPF_LD_IMM64 {
                    return Err(String::from("invalid LD_IMM64 reloc"));
                }
                tc_insns[r_offset + 1] =
                    (tc_insns[r_offset + 1] & 0x0f) | (BPF_PSEUDO_MAP_FD << 4);
                tc_insns[r_offset + 4..r_offset + 8].copy_from_slice(&map_fd.to_le_bytes());
                tc_insns[r_offset + 12..r_offset + 16].copy_from_slice(&0i32.to_le_bytes());
            }
        }
    }

    let (prog_fd, verifier_log) = match bpf_prog_load_sched_cls(
        &tc_insns,
        &parsed.license,
        "ark_shaper_tc",
        BPF_TCX_EGRESS,
    ) {
        Ok(res) => res,
        Err(_) => bpf_prog_load_sched_cls(&tc_insns, &parsed.license, "ark_shaper_tc", 0)?,
    };

    Ok((prog_fd, tc_insns.len() / 8, verifier_log))
}

pub fn load_ark_shaper_elf(elf: &[u8]) -> Result<LoadedArkBpf, String> {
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

    let (prog_fd, insn_count, verifier_log) = relocate_and_load(&parsed, &map_by_sym)?;

    Ok(LoadedArkBpf {
        prog_fd,
        cfg_map_fd: take_named_map(&mut named_maps, "ark_cfg_map")?,
        state_map_fd: take_named_map(&mut named_maps, "ark_state_map")?,
        flow_map_fd: take_named_map(&mut named_maps, "ark_flow_map")?,
        swarm_map_fd: take_named_map(&mut named_maps, "ark_swarm_map")?,
        stats_map_fd: take_named_map(&mut named_maps, "ark_stats_map")?,
        insn_count,
        verifier_log,
    })
}

pub fn create_swarm_map_standalone() -> Result<Fd, String> {
    bpf_map_create(BPF_MAP_TYPE_LRU_HASH, 4, 24, 512, 0, "ark_swarm_map")
}

/// Relocate ELF against already-pinned maps for atomic zero-drop `reload-prog`.
pub fn reload_prog_with_existing_maps(
    elf: &[u8],
    existing: &[(&str, i32)],
) -> Result<(Fd, usize, String), String> {
    let parsed = parse_bpf_elf(elf)?;
    let mut map_by_sym: Vec<(usize, i32)> = Vec::with_capacity(8);

    for (sym_i, sym) in parsed.symbols.iter().enumerate() {
        if sym.st_shndx as usize == parsed.maps_idx && !sym.name.is_empty() {
            let fd = existing
                .iter()
                .find(|(n, _)| *n == sym.name.as_str())
                .map(|(_, fd)| *fd)
                .ok_or_else(|| format!("missing pinned map for '{}'", sym.name))?;
            map_by_sym.push((sym_i, fd));
        }
    }

    relocate_and_load(&parsed, &map_by_sym)
}
