#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
ARK Router: Comprehensive i18n Coverage & Quality Auditor
Validates:
  1. Multiline GNU gettext PO syntax, duplicate msgids, empty/fuzzy msgstrs,
     untranslated PT-BR entries in EN, Portunglish/PT diacritic leaks in EN,
     (EN) suffix artifacts, apostrophe-truncated EN sentences, and PO parity.
  2. Full JS lexer extraction across src/core/*.js, src/modules/*.js, and
     telemetry.js (no length caps, no semicolon blacklist) covering _t(),
     E() tags, ternaries, object properties, DOM assignments, <optgroup label>,
     new Error(), and unwrapped PT-BR concatenations / template literals.
  3. Theme & template localization across ark-theme.js, ark-guides.js,
     header.ut, header.htm, and standalone starlink/index.html.
"""

import argparse
import json
import os
import re
import sys

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")
if hasattr(sys.stderr, "reconfigure"):
    sys.stderr.reconfigure(encoding="utf-8")

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
MODULES_DIR = os.path.join(REPO_DIR, "src", "modules")
CORE_DIR = os.path.join(REPO_DIR, "src", "core")
FORMATTERS_FILE = os.path.join(CORE_DIR, "formatters.js")
TELEMETRY_FILE = os.path.join(
    REPO_DIR, "root", "www", "luci-static", "resources", "view", "equipe-dashboard", "telemetry.js"
)
ARK_THEME_FILE = os.path.join(REPO_DIR, "root", "www", "luci-static", "ark", "ark-theme.js")
ARK_GUIDES_FILE = os.path.join(REPO_DIR, "root", "www", "luci-static", "ark", "ark-guides.js")
HEADER_UT_FILE = os.path.join(
    REPO_DIR, "root", "usr", "share", "ucode", "luci", "template", "themes", "ark", "header.ut"
)
HEADER_HTM_FILE = os.path.join(
    REPO_DIR, "root", "usr", "lib", "lua", "luci", "view", "themes", "ark", "header.htm"
)
STARLINK_HTML_FILE = os.path.join(REPO_DIR, "root", "www", "starlink", "index.html")

_PO_UNESCAPE_MAP = {
    "n": "\n",
    "t": "\t",
    "r": "\r",
    '"': '"',
    "\\": "\\",
}

# Leading emoji/symbol stripping mirroring translateText() in src/core/formatters.js
ICON_PREFIX_RE = re.compile(
    r"^((?:[\U00010000-\U0010ffff]|\uFE0F|[\u2000-\u3300]|[\u2600-\u27BF]|●|↓|↑)\s*)+"
)

# Portuguese & Spanish diacritics (Latin-1 accented letters)
PT_DIACRITIC_RE = re.compile(r"[ãõçáéíóúâêôàüñÃÕÇÁÉÍÓÚÂÊÔÀÜÑ]")
PT_ONLY_DIACRITIC_RE = re.compile(r"[ãõçêôâàÃÕÇÊÔÂÀ]")

# Legitimate non-ASCII words/autonyms/proper nouns allowed in English text
EN_ALLOWED_DIACRITIC_WORDS_RE = re.compile(
    r"\b(?:Português|Español|Français|Deutsch|Türkiye|São\s+Paulo|naïve|résumé|café|cliché|façade)\b",
    re.IGNORECASE,
)

# Native language self-names / descriptions intentionally kept verbatim across languages
AUTONYM_EXACT_ALLOW = {
    "Português",
    "Português (Brasil)",
    "Español",
    "English",
    "International English with technical networking terms",
    "Español neutro para routers y administración de red",
}

# Unmistakable Portuguese/Spanish words & phrases that must NEVER appear in English msgstr
# Carefully vetted to contain ZERO valid English networking/UI words.
EN_FORBIDDEN_PT_WORDS_RE = re.compile(
    r"(?<![.\w-])(?:"
    r"não|você|vocês|opção|opções|ação|ações|configuração|configurações|configurar|configurado|configurada|"
    r"roteador|roteadores|dispositivo|dispositivos|aparelho|aparelhos|conexão|conexões|velocidade|latência|"
    r"segurança|usuário|usuários|usuarios|padrão|padrões|automático|automática|ativar|desativar|ativado|desativado|"
    r"ativada|desativada|ligado|desligado|ligada|desligada|desabilitado|habilitado|habilitar|desabilitar|"
    r"reiniciar|reiniciando|salvar|salvando|salvo|salvamento|alterações|alteração|falha|falhou|sucesso|aviso|atenção|"
    r"memória|tráfego|largura|operadora|provedor|visitantes|convidados|bloqueio|bloquear|bloqueado|bloqueados|"
    r"desbloquear|liberar|liberado|liberada|painel|aguarde|aguardando|carregando|nenhum|nenhuma|obrigatório|obrigatória|"
    r"recomendado|recomendada|indisponível|disponível|desconhecido|desconhecida|inválido|inválida|"
    r"endereço|endereços|máscara|concessão|concessões|domínio|domínios|serviço|serviços|servidor|servidores|"
    r"regra|regras|tabela|tabelas|rádio|rádios|pacote|pacotes|sessão|sessões|túnel|túneis|chave|chaves|"
    r"certificado|certificados|gráfico|gráficos|diagnóstico|saúde|desempenho|qualidade|ruído|interferência|"
    r"cobertura|alcance|otimização|otimizações|otimizar|proteção|privacidade|gerenciamento|gerenciar|"
    r"monitoramento|monitorar|histórico|relatório|resumo|detalhes|informações|informação|ajuda|dica|dicas|"
    r"etapa|etapas|botão|aparência|idioma|país|região|fuso|horário|relógio|armazenamento|compartilhamento|"
    r"restauração|atualização|atualizar|reinicialização|desligamento|inicialização|manutenção|limpeza|"
    r"reparo|reparar|correção|corrigir|validação|validar|verificação|verificar|medição|leitura|análise|"
    r"auditoria|inspeção|margem|consumo|recolher|expandir|voltar|avançar|desfazer|descartar|sincronizado|"
    r"sincronizar|portadora|coexistência|vizinhas|ponte|móvel|ilimitado|sugestão|concluído|enfileiramento|"
    r"conectado|conectada|conectados|desconectado|desconectados|jogos|horas|minutos|segundos|semanas|meses|"
    r"modo|puro|pura|limites|limite|cliente|clientes|tentando|restabelecer|balanceamento|"
    r"converter|convertendo|criando|excluindo|excluir|definitivamente|executar|executando|comparativo|"
    r"calibrado|calibrar|impressora|impressoras|modelo|modelos|adicional|adicionais|redirecionamento|"
    r"incorreta|incorreto|tente|novamente|recarregando|recarregar|expandindo|fixado|fixar|indicam|"
    r"obtidos|obtido|linhas|efetiva|efetivo|alternar|alterar|aplicar|aplicando|aplicado|aplicada|"
    r"remover|removendo|removido|removida|atualizando|baixar|baixando|copiar|copiado|enviar|enviando|"
    r"iniciar|iniciando|iniciado|iniciada|parar|parando|parado|parada|testar|testando|testado|"
    r"instalar|instalando|instalado|instalada|desinstalar|desinstalando|restaurar|restaurando|restaurado|"
    r"limpar|limpando|limpo|mudar|trocar|definir|definido|definida|escolher|selecionar|selecionado|"
    r"desconectar|conectar|conectando|desconectando|pausar|pausado|pausada|ocultar|oculto|oculta|"
    r"mostrar|exibir|exibindo|fechar|abrir|abrindo|gerar|gerando|gerado|importar|exportar|editar|editando|"
    r"adicionar|adicionando|adicionado|criar|criado|criada|habilitando|desabilitando|ativando|desativando|"
    r"alinhamento|alinhar|obstrução|satélites|antena|antenas|cabos|cabo|fibra|sinal|ruido|faixa|faixas|"
    r"banda|porta|portas|senha|senhas|rede|redes|perfil|perfis|canais|arquivo|arquivos|pasta|pastas|"
    r"disco|discos|temperatura|processador|núcleo|núcleos|energia|desligar|ligar|acesso|remoto|externo|interno|"
    r"estático|dinâmico|rápido|lento|forte|fraco|estável|instável|seguro|livre|livres|usado|ocupado|vazio|completo|"
    r"ao|por|com\s+[a-zA-Z]+|para\s+[a-zA-Z]+|"
    r"sem\s+fio|com\s+fio|em\s+(?:uso|execução|ram|lan|wan|modo|mode|rede|network|ponte|bridge|andamento|espera|branco)|"
    r"na\s+(?:rede|wan|lan|porta|flash|tabela|lista|tela|aba)|"
    r"da\s+(?:rede|wan|lan|internet|operadora|porta|tabela|lista|cpu|ram|flash|antena|vpn|conexão)|"
    r"do\s+(?:wi-?fi|roteador|sistema|modem|canal|link|servidor|cliente|dispositivo|painel|firewall|dns|sqm|wan|lan)|"
    r"no\s+(?:salvamento|painel|roteador|sistema|cabo|canal)|"
    r"de\s+(?:rede|network|perfil|profile|overhead|banda|acesso|dados|segurança|configuração|sistema|porta|canal)|"
    r"ver\s+(?:password|senha|detalhes|log|logs|mais|tudo|status|regras)|"
    r"confirm\s+e\s+|save\s+e\s+|e\s+(?:converter|aplicar|apply|reboot|reiniciar|salvar|ativar|desativar|excluir|remover|restaurar)|"
    r"apenas|somente|enquanto|quando|antes\s+de|depois\s+de|acima\s+de|abaixo\s+de|"
    r"todos\s+os|todas\s+as|este\s+roteador|este\s+aparelho|este\s+dispositivo|sua\s+rede|seu\s+roteador|"
    r"añadir|contraseña|enrutador|configuración|inalámbric[ao]|conexión|velocidad|latencia|guardar|cambios|"
    r"invitados|funciones|opcionales|puerta\s+de\s+enlace"
    r")(?![\w-])",
    re.IGNORECASE,
)

# Broader PT-BR detector for scanning PT-BR source code and untranslated identity entries
PT_SOURCE_WORDS_RE = re.compile(
    r"(?<![.\w-])(?:"
    r"não|você|vocês|opção|opções|ação|ações|configuração|configurações|configurar|configurado|configurada|"
    r"roteador|roteadores|dispositivo|dispositivos|aparelho|aparelhos|conexão|conexões|velocidade|latência|"
    r"segurança|usuário|usuários|usuarios|padrão|padrões|automático|automática|ativar|desativar|ativado|desativado|"
    r"ativada|desativada|ligado|desligado|ligada|desligada|desabilitado|habilitado|habilitar|desabilitar|"
    r"reiniciar|reiniciando|salvar|salvando|salvo|alterações|alteração|falha|falhou|sucesso|aviso|atenção|"
    r"memória|tráfego|largura|operadora|provedor|visitantes|convidados|bloqueio|bloquear|bloqueado|bloqueados|"
    r"desbloquear|liberar|liberado|painel|aguarde|aguardando|carregando|nenhum|nenhuma|obrigatório|obrigatória|"
    r"recomendado|recomendada|indisponível|disponível|desconhecido|desconhecida|inválido|inválida|"
    r"endereço|endereços|máscara|concessão|concessões|domínio|domínios|serviço|serviços|servidor|servidores|"
    r"regra|regras|tabela|tabelas|rádio|rádios|pacote|pacotes|sessão|sessões|túnel|túneis|chave|chaves|"
    r"certificado|certificados|gráfico|gráficos|diagnóstico|saúde|desempenho|qualidade|ruído|interferência|"
    r"cobertura|alcance|otimização|otimizações|otimizar|proteção|privacidade|gerenciamento|gerenciar|"
    r"monitoramento|monitorar|histórico|relatório|resumo|detalhes|informações|informação|ajuda|dica|dicas|"
    r"etapa|etapas|botão|aparência|idioma|país|região|fuso|horário|relógio|armazenamento|compartilhamento|"
    r"restauração|atualização|atualizar|reinicialização|desligamento|inicialização|manutenção|limpeza|"
    r"reparo|reparar|correção|corrigir|validação|validar|verificação|verificar|medição|leitura|análise|"
    r"auditoria|inspeção|margem|consumo|recolher|expandir|voltar|avançar|desfazer|descartar|sincronizado|"
    r"sincronizar|portadora|coexistência|vizinhas|ponte|móvel|ilimitado|sugestão|concluído|enfileiramento|"
    r"rede|redes|porta|portas|canais|senha|senhas|modo|banda|sinal|cabo|fibra|limite|limites|"
    r"filtro|filtros|fechar|abrir|aplicar|aplicando|limpar|limpando|remover|excluir|editar|adicionar|criar|"
    r"testar|testando|instalar|instalando|instalado|desinstalar|geral|avançado|básico|conectado|conectada|"
    r"conectados|desconectado|desconectados|ativo|ativa|ativos|ativas|inativo|inativa|inativos|oculto|visível|"
    r"externo|interno|estático|dinâmico|rápido|lento|forte|fraco|estável|instável|seguro|livre|livres|"
    r"usado|ocupado|vazio|completo|pendente|parado|pausado|detectado|encontrado|alterado|restaurado|"
    r"exportado|importado|gerado|enviado|recebido|perdido|antena|antenas|lista|listas|campo|campos|"
    r"cartão|janela|tela|página|tema|perfil|perfis|nível|faixa|faixas|pilha|dupla|linha|tipo|nome|"
    r"escolhe|toque|clique|digite|informe|insira|defina|mantenha|evite|ative|desative|marque|desmarque|"
    r"selecione|verifique|confira|mostrar|exibir|ocultar|permite|impede|garante|reduz|aumenta|melhora|"
    r"controla|protege|bloqueia|detecta|mede|calcula|ajusta|aplica|salva|carrega|reinicia|limpa|remove|"
    r"cria|abre|fecha|aguarda|iniciou|terminou|parou|retornou|encontrou|exige|requer|precisa|necessário|"
    r"pronto|pronta|sempre|nunca|ainda|outro|outra|muito|pouco|tudo|nada|cada|onde|qual|quais|mestre|"
    r"satélite|entrada|saída|subida|descida|baixar|copiar|colar|recarregar|recarregando|cancelar|confirmar|"
    r"continuar|pular|tentar|escolher|selecionar|buscar|pesquisar|jogos|horas|hora|minutos|segundos|semanas|"
    r"meses|extremo|sem\s+fio|com\s+fio|em\s+uso|em\s+ram|\d+\s+no\s+wi-?fi|conectados?\s+no\s+wi-?fi|na\s+rede|da\s+rede|do\s+roteador|"
    r"para\s+(?:o|a|os|as|evitar|garantir|manter|ativar|desativar|alterar|configurar|usar|conectar|jogos)|"
    r"invitados|funciones|opcionales|puerta\s+de\s+enlace|canal\s+\d"
    r")(?![\w-])",
    re.IGNORECASE,
)

# Backwards-compatible alias
PT_REGEX = PT_SOURCE_WORDS_RE

EN_SUFFIX_ARTIFACT_RE = re.compile(r"\(EN\)\s*$", re.IGNORECASE)
EN_TRUNCATED_CONTRACTION_RE = re.compile(
    r"\b(?:doesn|don|won|isn|aren|wasn|weren|couldn|wouldn|shouldn|haven|hasn|hadn|didn|ain)$",
    re.IGNORECASE,
)
PRINTF_PLACEHOLDER_RE = re.compile(r"(?<!\d)%(?:\d+\$)?(?:\.\d+)?[sdfiu]")
BRACE_PLACEHOLDER_RE = re.compile(r"\{[0-9]+\}|\{[a-zA-Z_][a-zA-Z0-9_]*\}")
HTML_TAG_RE = re.compile(
    r"<(/?)(strong|b|em|i|u|br|code|span|small|p|div|a|ul|ol|li|h[1-6]|hr|pre|sub|sup|mark|kbd|abbr)\b[^>]*>",
    re.IGNORECASE,
)

# Non-UI string filters (CSS, paths, URLs, class lists, commands)
CSS_STYLE_RE = re.compile(
    r"^(?:[a-z-]+\s*:\s*[^;]+;\s*)+$|^(?:display|margin|padding|color|background|border|font-size|width|height|gap|flex|grid|align-items|justify-content|position|top|left|right|bottom|z-index|opacity|cursor|overflow|transform|transition|box-shadow)\s*:",
    re.IGNORECASE,
)
PURE_CODE_RE = re.compile(r"^[a-z0-9_\-\.\:\/\@\%\+\=\,\;\|\&\$\#\(\)\[\]\{\}\s]+$")
CSS_SELECTOR_RE = re.compile(
    r"^(?:[\.#\[\]\*\>\~\+\:a-zA-Z0-9_\-=\"\'\s,\(\)]+)$"
)


def is_pt_source_text(text):
    """Return True if a source string looks like Portuguese user-facing text."""
    if not text:
        return False
    s = text.strip()
    if len(s) < 2:
        return False
    if s in AUTONYM_EXACT_ALLOW:
        return False
    if s.startswith(("/", "http://", "https://", "cbi-", "ark-", "ex-", "lucide", "#", "rgba(", "rgb(", "var(--", "sudo ")):
        return False
    if CSS_STYLE_RE.match(s):
        return False
    if PURE_CODE_RE.match(s) and not PT_SOURCE_WORDS_RE.search(s):
        return False
    cleaned = EN_ALLOWED_DIACRITIC_WORDS_RE.sub("", s)
    if PT_DIACRITIC_RE.search(cleaned):
        return True
    if PT_SOURCE_WORDS_RE.search(cleaned):
        return True
    return False


def is_en_translation_pt_leak(msgid, msgstr):
    """Check if an EN msgstr has untranslated PT-BR, Portunglish, (EN) tag, or truncation."""
    if not msgid:
        return None
    if not msgstr:
        return ("empty_msgstr", "empty msgstr")
    if EN_SUFFIX_ARTIFACT_RE.search(msgstr):
        return ("en_suffix_artifact", "contains '(EN)' suffix artifact")
    if EN_TRUNCATED_CONTRACTION_RE.search(msgstr.strip()):
        return ("en_truncated", "apostrophe-truncated contraction")
    if (
        len(msgid) >= 40
        and msgid[-1] in ".?!:"
        and msgstr[-1].isalpha()
        and len(msgstr) < len(msgid) * 0.65
    ):
        return ("en_truncated", "apostrophe-truncated sentence")

    if msgstr == msgid:
        if msgid.strip() in AUTONYM_EXACT_ALLOW:
            return None
        cleaned = EN_ALLOWED_DIACRITIC_WORDS_RE.sub("", msgid)
        if PT_DIACRITIC_RE.search(cleaned) or PT_SOURCE_WORDS_RE.search(cleaned):
            return ("en_untranslated_pt", "msgstr == msgid (untranslated PT-BR)")
        return None

    cleaned_v = EN_ALLOWED_DIACRITIC_WORDS_RE.sub("", msgstr)
    if PT_DIACRITIC_RE.search(cleaned_v):
        return ("en_portunglish", "PT/ES diacritic leaked into EN msgstr")
    m_pt = EN_FORBIDDEN_PT_WORDS_RE.search(cleaned_v)
    if m_pt:
        return ("en_portunglish", f"PT/ES word '{m_pt.group(0)}' leaked into EN msgstr")
    return None


def extract_placeholders(text):
    """Return normalized sorted (printf_placeholders, brace_placeholders) for parity validation."""
    s = (text or "").replace("%%", "")
    return sorted(PRINTF_PLACEHOLDER_RE.findall(s)), sorted(BRACE_PLACEHOLDER_RE.findall(s))


def extract_html_tags(text):
    """Return normalized sorted HTML tag tokens (ignoring math comparisons like '< 64 MB')."""
    tags = []
    for slash, name in HTML_TAG_RE.findall(text or ""):
        low = name.lower()
        tags.append(low if low in ("br", "hr") else (("/" if slash else "") + low))
    return sorted(tags)


def check_po_parity_artifacts(entries):
    """Return (placeholder_mismatches, html_tag_mismatches) for a PO catalog's entries."""
    ph_bad = []
    html_bad = []
    for key, (val, ln) in entries.items():
        if not key or not val:
            continue
        k_ph = extract_placeholders(key)
        v_ph = extract_placeholders(val)
        if k_ph != v_ph:
            ph_bad.append((ln, k_ph, v_ph, key, val))
        k_html = extract_html_tags(key)
        v_html = extract_html_tags(val)
        if k_html != v_html:
            html_bad.append((ln, k_html, v_html, key, val))
    return ph_bad, html_bad


def _unescape_po(raw):
    return re.sub(r'\\([ntr"\\])', lambda m: _PO_UNESCAPE_MAP[m.group(1)], raw)


def _validate_po_quoted_line(raw_quoted):
    """Validate raw PO string literal syntax; return (ok, error_reason, unescaped_value)."""
    s = raw_quoted.strip()
    if len(s) < 2 or not s.startswith('"') or not s.endswith('"'):
        return False, "malformed or unclosed PO string quote", ""
    inner = s[1:-1]
    i = 0
    n = len(inner)
    while i < n:
        if inner[i] == "\\":
            if i + 1 >= n:
                return False, "dangling backslash escaping closing quote", ""
            i += 2
            continue
        if inner[i] == '"':
            return False, "unescaped double quote inside PO string", ""
        i += 1
    return True, None, _unescape_po(inner)


def parse_po_file(path):
    """
    Full multiline PO parser with syntax, duplicate, empty, and fuzzy validation.
    Returns dict: {entries: {msgid: (msgstr, line)}, syntax_errors, duplicates, empty, fuzzy}.
    """
    result = {
        "entries": {},
        "syntax_errors": [],
        "duplicates": [],
        "empty": [],
        "fuzzy": [],
    }
    if not os.path.isfile(path):
        return result

    with open(path, "r", encoding="utf-8") as f:
        lines = f.readlines()

    cur_id = None
    cur_str = None
    cur_line = 0
    state = None
    is_fuzzy = False

    def flush():
        nonlocal cur_id, cur_str, cur_line, state, is_fuzzy
        if cur_id is not None and cur_str is not None:
            if cur_id != "":
                if is_fuzzy:
                    result["fuzzy"].append((cur_line, cur_id))
                if cur_str == "":
                    result["empty"].append((cur_line, cur_id))
                if cur_id in result["entries"]:
                    prev_line = result["entries"][cur_id][1]
                    result["duplicates"].append((cur_line, prev_line, cur_id))
                result["entries"][cur_id] = (cur_str, cur_line)
            is_fuzzy = False
        cur_id = None
        cur_str = None
        cur_line = 0
        state = None

    for line_no, raw_line in enumerate(lines, 1):
        line = raw_line.strip()
        if not line:
            if state == "msgstr":
                flush()
            continue
        if line.startswith("#"):
            if state == "msgstr":
                flush()
            if line.startswith("#,") and "fuzzy" in line:
                is_fuzzy = True
            continue

        if line.startswith("msgid "):
            flush()
            ok, err, val = _validate_po_quoted_line(line[6:])
            if not ok:
                result["syntax_errors"].append((line_no, err, line[:100]))
                # Best-effort fallback extraction so downstream checks still inspect
                val = _unescape_po(line[7:-1]) if len(line) >= 8 else ""
            cur_id = val
            cur_str = None
            cur_line = line_no
            state = "msgid"
        elif line.startswith("msgstr ") and cur_id is not None:
            ok, err, val = _validate_po_quoted_line(line[7:])
            if not ok:
                result["syntax_errors"].append((line_no, err, line[:100]))
                val = _unescape_po(line[8:-1]) if len(line) >= 9 else ""
            cur_str = val
            state = "msgstr"
        elif line.startswith('"'):
            ok, err, val = _validate_po_quoted_line(line)
            if not ok:
                result["syntax_errors"].append((line_no, err, line[:100]))
                val = _unescape_po(line[1:-1]) if len(line) >= 2 else ""
            if state == "msgid" and cur_id is not None:
                cur_id += val
            elif state == "msgstr" and cur_str is not None:
                cur_str += val
        else:
            if state == "msgstr":
                flush()

    flush()
    return result


def load_po_catalogs():
    """Load and validate po/en/ark.po, po/es/ark.po, and po/pt-br/ark.po."""
    po_dir = os.path.join(REPO_DIR, "po")
    catalogs = {}
    for lang in ("en", "es", "pt-br"):
        p = os.path.join(po_dir, lang, "ark.po")
        catalogs[lang] = parse_po_file(p)
    if not catalogs["en"]["entries"] or not catalogs["es"]["entries"]:
        print(f"ERRO: Arquivos .po não encontrados ou vazios em {po_dir}", file=sys.stderr)
        sys.exit(1)
    return catalogs


def load_dictionaries():
    """Backward-compatible helper returning (en_keys_set, es_keys_set)."""
    cats = load_po_catalogs()
    return set(cats["en"]["entries"].keys()), set(cats["es"]["entries"].keys())


BACKEND_ES_PT_LEAK_RE = re.compile(
    r"(?<![.\w-])(?:"
    r"nao|não|invalido|invalida|inválido|inválida|indisponivel|indisponível|"
    r"configuracao|configuração|silício|protecao|proteção|conexao|conexão|"
    r"usuário|roteador|desnecessario|desnecessário|relogio|relógio|"
    r"armazenamento|operacao|operação|verificacao|verificação|atualizacao|atualização|"
    r"instalacao|instalação|seguranca|segurança|requisicao|requisição|padrao|padrão|"
    r"falha|desativar|ativar|rejeitado|particoes|partições|removiveis|removíveis|remocao|remoção|"
    r"baixar|pela|pelo|exige|sem\s+conexao|sem\s+acesso"
    r")(?![\w-])",
    re.IGNORECASE,
)

# Additional ASCII PT-BR stems commonly written unaccented in POSIX shell stderr/messages
BACKEND_ASCII_PT_LEAK_RE = re.compile(
    r"(?<![.\w-])(?:"
    r"nao|invalido|invalida|indisponivel|indisponiveis|configuracao|silicio|protecao|conexao|"
    r"memoria|obrigatorio|obrigatoria|usuario|roteador|autorizado|autorizada|desnecessario|"
    r"relogio|armazenamento|parametro|parametros|operacao|verificacao|atualizacao|instalacao|"
    r"seguranca|requisicao|padrao|minimo|maximo|saude|coerencia|travessia|resolucao|deduplicacao"
    r")(?![\w-])",
    re.IGNORECASE,
)

BACKEND_UI_MODULES = [
    "root/usr/lib/ark/modules/ezsetup.sh",
    "root/usr/lib/ark/modules/doctor.sh",
    "root/usr/lib/ark/modules/doctor_adv.sh",
    "root/usr/lib/ark/modules/sqm.sh",
    "root/usr/lib/ark/modules/network.sh",
    "root/usr/lib/ark/modules/network_ipv6_mwan.sh",
    "root/usr/lib/ark/modules/wifi.sh",
    "root/usr/lib/ark/modules/devices.sh",
    "root/usr/lib/ark/modules/rrm.sh",
    "root/usr/lib/ark/modules/rrm_adv.sh",
    "root/usr/lib/ark/modules/speedify.sh",
    "root/usr/lib/ark/modules/vpn.sh",
    "root/usr/lib/ark/modules/adblock.sh",
    "root/usr/lib/ark/modules/system_hardware_leds.sh",
    "root/usr/lib/ark/modules/system.sh",
    "root/usr/lib/ark/modules/storage_wol.sh",
    "root/usr/lib/ark/modules/starlink.sh",
    "root/usr/lib/ark/modules/netwatch.sh",
    "root/usr/lib/ark/common.sh",
    "root/usr/lib/ark/led.sh",
    "root/usr/libexec/ark-starlink-telemetry",
    "root/www/cgi-bin/ark-mesh-export",
    "root/www/cgi-bin/ark-starlink-telemetry",
    "root/usr/sbin/equipe-dashboard-control",
]

BACKEND_MACHINE_TOKENS = frozenset({
    "sysfs", "name", "type", "color", "trigger", "brightness", "hex_color", "none",
    "applied", "platform_or_driver_blocked", "wpad_not_full", "invalid_ft_sae_key",
    "no_eligible_sae_ssid", "qsdk_blocked", "apply_preset_failed", "daemon_not_found",
    "no_leds", "speedify-connect-failed", "speedify-standby-awaiting-login",
    "speedify-runtime-failed", "error: missing card_id",
})


def load_formatters_block_regexes(block_kind):
    """Extract .replace(/.../, '...') rules from ptCore, en, or es block in formatters.js."""
    rules = []
    if not os.path.isfile(FORMATTERS_FILE):
        return rules
    with open(FORMATTERS_FILE, "r", encoding="utf-8") as f:
        code = f.read()
    if block_kind == "ptCore":
        m = re.search(r"const ptCore = coreText(.*?);\s*\n\tif \(typeof dashboardLanguage", code, re.S)
    else:
        m = re.search(rf"if\s*\(\s*dashboardLanguage\s*===\s*['\"]{block_kind}['\"]\s*\)\s*\{{(.*?)\n\t\}}", code, re.S)
    if not m:
        return rules
    for rm in re.finditer(r"\.replace\(\s*/((?:\\.|[^/\\])+)/([gim]*)\s*,\s*(['\"])((?:\\.|(?!\3).)*)\3\s*\)", m.group(1)):
        pat, flags_s, _, rep = rm.groups()
        flags = re.IGNORECASE if "i" in flags_s else 0
        py_rep = re.sub(r"\$(\d+)", r"\\\1", rep)
        try:
            rules.append((re.compile(pat, flags), py_rep))
        except re.error:
            pass
    return rules


def load_formatters_en_regexes():
    """Extract English fallback .replace(/.../, '...') rules from src/core/formatters.js."""
    return load_formatters_block_regexes("en")


def _extract_balanced_dq(text, open_quote_idx):
    """Parse a shell double-quoted string respecting $(...) substitutions and escapes."""
    i = open_quote_idx + 1
    n = len(text)
    buf = []
    while i < n:
        ch = text[i]
        if ch == "\\" and i + 1 < n:
            buf.append(text[i:i + 2])
            i += 2
            continue
        if ch == "$" and i + 1 < n and text[i + 1] == "(":
            depth = 1
            j = i + 2
            while j < n and depth > 0:
                if text[j] == "\\" and j + 1 < n:
                    j += 2
                    continue
                if text[j] == "(":
                    depth += 1
                elif text[j] == ")":
                    depth -= 1
                j += 1
            buf.append(text[i:j])
            i = j
            continue
        if ch == '"':
            return "".join(buf), i + 1
        buf.append(ch)
        i += 1
    return None, open_quote_idx + 1


def _extract_shell_token(text, idx):
    """Extract one shell double- or single-quoted argument token starting near idx."""
    n = len(text)
    while idx < n and text[idx].isspace():
        idx += 1
    if idx >= n:
        return None, idx
    q = text[idx]
    if q == '"':
        val, end_i = _extract_balanced_dq(text, idx)
        if val is not None and text[end_i:end_i + 2] == '\'"':
            # Join adjacent '...''"$var"'"..." concatenations common in JSON printf templates
            pass
        return val, end_i
    if q == "'":
        end_i = text.find("'", idx + 1)
        if end_i == -1:
            return None, idx + 1
        return text[idx + 1:end_i], end_i + 1
    return None, idx


def _norm_shell_samples(raw):
    """Expand shell variables and format placeholders into representative runtime samples."""
    def _def_sub(m):
        inner = m.group(1)
        if ":-" in inner:
            dflt = inner.split(":-", 1)[1]
            return dflt if dflt else "10"
        return "10"

    base = re.sub(r"\$\(\([^)]+\)\)", "128", raw)
    base = re.sub(r"\$\([^)]+\)", "DMZ", base)
    base_nonempty = re.sub(r"\$\{([^}]+)\}", _def_sub, base)
    base_nonempty = re.sub(r"\$[A-Za-z0-9_]+", "10", base_nonempty).replace("%s", "10").replace("%d", "10")

    # Also build variant where trailing optional ${var} (no default, e.g. ${intercept_desc}) expands to empty
    base_opt_empty = re.sub(r"\$\{([a-zA-Z0-9_]+)\}", lambda m: "" if any(s in m.group(1) for s in ("desc", "suffix", "extra", "note")) else "10", base)
    base_opt_empty = re.sub(r"\$\{([^}]+)\}", _def_sub, base_opt_empty)
    base_opt_empty = re.sub(r"\$[A-Za-z0-9_]+", "10", base_opt_empty).replace("%s", "10").replace("%d", "10")

    samples = [base_nonempty]
    if base_opt_empty != base_nonempty:
        samples.append(base_opt_empty)
    return samples


def _apply_regex_rules(text, rules):
    """Apply ordered formatters.js regexes and report (result_text, matched_any)."""
    out = text
    matched = False
    for rx, rep in rules:
        if rx.search(out):
            matched = True
            out = rx.sub(rep, out)
    return out, matched


def _check_backend_string_covered(raw, en_entries, es_entries, en_rules, es_rules, pt_norm_rules):
    """Verify whether a backend UI string is covered in EN and ES via PO or formatters.js."""
    s = raw.replace('\\"', '"').replace("\\'", "'").replace("\\n", "").strip()
    if not s or len(s) < 2 or s in BACKEND_MACHINE_TOKENS or s.startswith("$"):
        return True, True, s
    if s == "CPU ($t_label)" or (re.fullmatch(r"[0-9A-Za-z_./:\-]+", s) and not re.search(r"[A-Za-z]{3,}", s)):
        return True, True, s

    en_ok = lookup_in_po(s, en_entries, require_non_identity_pt=True)
    es_ok = lookup_in_po(s, es_entries, require_non_identity_pt=False)
    if en_ok and es_ok:
        return True, True, s

    for sample in _norm_shell_samples(s):
        pt_normed, _ = _apply_regex_rules(sample, pt_norm_rules)
        if not en_ok:
            if pt_normed != sample and lookup_in_po(pt_normed, en_entries, require_non_identity_pt=True):
                en_ok = True
            else:
                out_en, m_en = _apply_regex_rules(pt_normed, en_rules)
                if m_en and not is_en_translation_pt_leak("x", out_en) and not BACKEND_ASCII_PT_LEAK_RE.search(out_en):
                    en_ok = True
        if not es_ok:
            if pt_normed != sample and lookup_in_po(pt_normed, es_entries, require_non_identity_pt=False):
                es_ok = True
            else:
                out_es, m_es = _apply_regex_rules(pt_normed, es_rules)
                if m_es and not PT_DIACRITIC_RE.search(out_es.replace("á", "").replace("é", "").replace("í", "").replace("ó", "").replace("ú", "").replace("ñ", "").replace("ü", "")) and not BACKEND_ES_PT_LEAK_RE.search(out_es):
                    es_ok = True
    return en_ok, es_ok, s


def scan_backend_ui_strings(en_entries, es_entries, en_rules, es_rules, pt_norm_rules):
    """Audit extractable user-facing backend strings across shell, ucode, and CGI endpoints."""
    leaks = []
    audited_count = 0
    seen_audited = set()

    for rel in BACKEND_UI_MODULES:
        path = os.path.join(REPO_DIR, rel)
        if not os.path.isfile(path):
            continue
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            lines = f.read().splitlines()

        for ln, line in enumerate(lines, 1):
            st = line.strip()
            if not st or st.startswith("#"):
                continue

            extracted = []

            # 1. add_check "<name>" "<status>" "<msg>" with balanced $(...) handling
            ac_idx = line.find("add_check ")
            if ac_idx != -1:
                c_name, p1 = _extract_shell_token(line, ac_idx + len("add_check "))
                _, p2 = _extract_shell_token(line, p1)
                c_msg, _ = _extract_shell_token(line, p2)
                if c_name:
                    extracted.append(("check_name", c_name))
                if c_msg:
                    extracted.append(("check_msg", c_msg))

            # 2. stderr error messages directed to >&2
            if ">&2" in line:
                for qm in re.finditer(r'(?:echo|printf)\s+(?:"((?:\\.|[^"\\])+)"|\'((?:\\.|[^\'\\])+)\')', line):
                    val = qm.group(1) if qm.group(1) is not None else qm.group(2)
                    if val and val not in ("%s", "%s\\n", "%s\n"):
                        extracted.append(("stderr", val))

            # 3. JSON user-facing status/error/reason/summary literals (skip multi-field object defs without sentences)
            if not re.search(r'"sysfs"\s*:\s*"%s"', line):
                clean_json_line = re.sub(r"""'\s*"(\$[a-zA-Z0-9_{}]+)"\s*'""", r"\1", line)
                for jm in re.finditer(r'"(?:error|message|reason|summary)"\s*:\s*"((?:\\.|[^"\\]){2,})"', clean_json_line):
                    val = jm.group(1)
                    if val not in ("%s", "ok", "true", "false"):
                        extracted.append(("json_msg", val))

            # 4. wifi_enhancer_update_status messages & stage/summary labels in wifi.sh
            if rel.endswith("wifi.sh"):
                m_we = re.search(r'wifi_enhancer_update_status\s+"([^"]+)"\s+"([^"]+)"\s+\S+\s+\S+\s+"([^"]+)"', line)
                if m_we:
                    extracted.append(("wifi_stage", m_we.group(2)))
                    extracted.append(("wifi_enh", m_we.group(3)))
                elif 534 <= ln <= 544:
                    m_wm = re.search(r'message="([^"]+)"', line)
                    if m_wm:
                        extracted.append(("wifi_enh", m_wm.group(1)))

            # 5. ezsetup.sh cleanup catalog & feature *_reason fields
            if rel.endswith("ezsetup.sh"):
                if 101 <= ln <= 123:
                    m_c = re.search(r"printf\s+'([^']+)'", line)
                    if m_c and m_c.group(1) != "%s":
                        extracted.append(("cleanup", m_c.group(1)))
                m_r = re.search(r'(?:[a-z0-9_]+_reason|reason)=["\']([^"\']+)["\']', line)
                if m_r and not m_r.group(1).startswith("$"):
                    extracted.append(("feat_reason", m_r.group(1)))

            # 6. system_hardware_leds.sh hardware/silicon/thermal/LED labels
            if rel.endswith("system_hardware_leds.sh"):
                m_hw = re.search(r'(?:offload_reason|irq_action|silicon_name|silicon_tuning_profile|silicon_ram_tier_desc|flash_type|cpu_arch_desc|cpu_freq_str|name|sub|label|hlabel)="([^"]+)"', line)
                if m_hw and not m_hw.group(1).startswith("$"):
                    extracted.append(("hw_label", m_hw.group(1)))

            # 7. speedify.sh power status & devices.sh speedtest progress/error strings
            if rel.endswith("speedify.sh"):
                m_sp = re.search(r'speedify_power_status_write\s+"[^"]+"\s+"([^"]+)"', line)
                if m_sp and not m_sp.group(1).startswith("$"):
                    extracted.append(("speedify_msg", m_sp.group(1)))
            if rel.endswith("devices.sh"):
                for m_st in re.finditer(r"'running\|[0-9]+\|([^']+)'", line):
                    extracted.append(("speedtest_msg", m_st.group(1)))
                m_ue = re.search(r'upload_error="([^"]+)"', line)
                if m_ue and m_ue.group(1):
                    extracted.append(("speedtest_err", m_ue.group(1)))

            for kind, raw in extracted:
                seen_audited.add(raw)
                en_ok, es_ok, clean = _check_backend_string_covered(
                    raw, en_entries, es_entries, en_rules, es_rules, pt_norm_rules
                )
                if not en_ok or not es_ok:
                    miss = []
                    if not en_ok:
                        miss.append("EN")
                    if not es_ok:
                        miss.append("ES")
                    leaks.append((rel, ln, kind, ",".join(miss), clean))

    audited_count = len(seen_audited)
    return leaks, audited_count


def handled_by_formatters_regex(fragment, rules):
    """Check if a concatenated PT-BR fragment is translated by formatters.js EN regexes."""
    if not rules:
        return False
    # Test fragment standalone and with synthetic value stubs on left/right
    samples = [
        fragment,
        fragment + "10",
        "10" + fragment,
        fragment + "SAMPLE",
        "SAMPLE" + fragment,
        "10" + fragment + "10",
    ]
    for sample in samples:
        out = sample
        for rx, rep in rules:
            out = rx.sub(rep, out)
        if out != sample and is_en_translation_pt_leak("x", out) is None:
            return True
    return False


def lookup_in_po(text, entries, require_non_identity_pt=False):
    """Mirror runtime translateText() lookup (exact, trimmed, non-breaking hyphen, icon-stripped)."""
    if not text:
        return True
    trimmed = text.strip()
    if not trimmed:
        return True
    m_ic = ICON_PREFIX_RE.match(trimmed)
    icon_prefix = m_ic.group(0) if m_ic else ""
    core = trimmed[len(icon_prefix):] if icon_prefix else trimmed
    candidates = [
        text,
        trimmed,
        trimmed.replace("\u2011", "-"),
    ]
    if icon_prefix and core:
        candidates.append(core)
        candidates.append(core.replace("\u2011", "-"))

    for cand in candidates:
        if cand in entries:
            val = entries[cand][0]
            if not val:
                continue
            if require_non_identity_pt and val == cand and is_pt_source_text(cand):
                continue
            return True
    return False


def lex_js_tokens(code):
    """
    Accurate JS tokenizer that strips comments and regex literals,
    tracks brace depth and string/template tokens, and folds static
    string+string concatenations ('a' + 'b' -> 'ab').
    """
    raw_tokens = []
    i = 0
    n = len(code)
    line = 1
    prev_sig = ""

    while i < n:
        c = code[i]
        if c == "\n":
            line += 1
            i += 1
            continue
        if c in " \t\r":
            i += 1
            continue
        # Line comment
        if c == "/" and i + 1 < n and code[i + 1] == "/":
            while i < n and code[i] != "\n":
                i += 1
            continue
        # Block comment
        if c == "/" and i + 1 < n and code[i + 1] == "*":
            i += 2
            while i + 1 < n and not (code[i] == "*" and code[i + 1] == "/"):
                if code[i] == "\n":
                    line += 1
                i += 1
            i += 2
            continue
        # Regex literal
        if c == "/" and prev_sig in ("", "op", "kw"):
            j = i + 1
            in_cls = False
            ok = False
            while j < n and code[j] != "\n":
                ch = code[j]
                if ch == "\\":
                    j += 2
                    continue
                if ch == "[":
                    in_cls = True
                elif ch == "]":
                    in_cls = False
                elif ch == "/" and not in_cls:
                    j += 1
                    while j < n and code[j].isalpha():
                        j += 1
                    ok = True
                    break
                j += 1
            if ok:
                raw_tokens.append(("regex", code[i:j], line, i, j))
                i = j
                prev_sig = "close"
                continue
        # Quoted string
        if c in ("'", '"'):
            quote = c
            start_line = line
            start_idx = i
            i += 1
            buf = []
            while i < n:
                ch = code[i]
                if ch == "\\" and i + 1 < n:
                    nxt = code[i + 1]
                    if nxt == "n":
                        buf.append("\n")
                    elif nxt == "t":
                        buf.append("\t")
                    elif nxt == "r":
                        buf.append("\r")
                    elif nxt == "u" and i + 5 < n:
                        try:
                            buf.append(chr(int(code[i + 2 : i + 6], 16)))
                            i += 6
                            continue
                        except ValueError:
                            buf.append(nxt)
                    else:
                        buf.append(nxt)
                    i += 2
                    continue
                if ch == quote:
                    i += 1
                    break
                if ch == "\n":
                    line += 1
                buf.append(ch)
                i += 1
            raw_tokens.append(("str", "".join(buf), start_line, start_idx, i))
            prev_sig = "close"
            continue
        # Template literal
        if c == "`":
            start_line = line
            start_idx = i
            i += 1
            buf = []
            has_expr = False
            while i < n:
                ch = code[i]
                if ch == "\\" and i + 1 < n:
                    buf.append(code[i + 1])
                    i += 2
                    continue
                if ch == "`":
                    i += 1
                    break
                if ch == "$" and i + 1 < n and code[i + 1] == "{":
                    has_expr = True
                    buf.append("${...}")
                    i += 2
                    brace = 1
                    while i < n and brace > 0:
                        if code[i] == "{":
                            brace += 1
                        elif code[i] == "}":
                            brace -= 1
                        elif code[i] == "\n":
                            line += 1
                        i += 1
                    continue
                if ch == "\n":
                    line += 1
                buf.append(ch)
                i += 1
            raw_tokens.append(("tpl_expr" if has_expr else "str", "".join(buf), start_line, start_idx, i))
            prev_sig = "close"
            continue
        # Identifier
        if c.isalpha() or c in "_$":
            j = i + 1
            while j < n and (code[j].isalnum() or code[j] in "_$"):
                j += 1
            w = code[i:j]
            raw_tokens.append(("id", w, line, i, j))
            prev_sig = (
                "kw"
                if w in ("return", "case", "throw", "in", "of", "typeof", "void", "delete", "new", "else", "do")
                else "id"
            )
            i = j
            continue
        # Number
        if c.isdigit():
            j = i + 1
            while j < n and (code[j].isalnum() or code[j] == "."):
                j += 1
            raw_tokens.append(("num", code[i:j], line, i, j))
            prev_sig = "num"
            i = j
            continue
        # Multi-char operators
        two = code[i : i + 2]
        three = code[i : i + 3]
        if three in ("===", "!=="):
            raw_tokens.append(("op", three, line, i, i + 3))
            i += 3
            prev_sig = "op"
            continue
        if two in ("==", "!=", "<=", ">=", "&&", "||", "+=", "=>"):
            raw_tokens.append(("op", two, line, i, i + 2))
            i += 2
            prev_sig = "op"
            continue
        raw_tokens.append(("punc", c, line, i, i + 1))
        prev_sig = "close" if c in ")]}" else "op"
        i += 1

    # Fold pure static string concatenations: ('str', a) + ('punc', '+') + ('str', b)
    folded = []
    idx = 0
    total = len(raw_tokens)
    while idx < total:
        tok = raw_tokens[idx]
        if tok[0] == "str":
            kind, val, ln, s_pos, e_pos = tok
            # Only fold when '+' is NOT preceded by another non-string expression binding tighter?
            # Actually in JS left-to-right '+', 'a' + 'b' when preceded by ( [ , : = ? return + is safe to fold.
            prev_t = folded[-1] if folded else None
            can_fold = (prev_t is None) or (
                prev_t[0] in ("punc", "op", "id")
                and prev_t[1] in ("(", "[", ",", ":", "=", "?", "+=", "return", "||", "&&", "{")
            )
            if can_fold:
                while (
                    idx + 2 < total
                    and raw_tokens[idx + 1][0] == "punc"
                    and raw_tokens[idx + 1][1] == "+"
                    and raw_tokens[idx + 2][0] == "str"
                ):
                    val += raw_tokens[idx + 2][1]
                    e_pos = raw_tokens[idx + 2][4]
                    idx += 2
            folded.append((kind, val, ln, s_pos, e_pos))
        else:
            folded.append(tok)
        idx += 1

    return folded


def _find_pt_only_guard_ranges(code):
    """Find character ranges of `if (dashboardLanguage === 'pt-br') { ... }` blocks."""
    ranges = []
    for m in re.finditer(
        r"if\s*\(\s*(?:window\.)?dashboardLanguage\s*===?\s*['\"]pt-br['\"]\s*\)\s*\{",
        code,
    ):
        start = m.end() - 1
        depth = 0
        i = start
        n = len(code)
        while i < n:
            if code[i] == "{":
                depth += 1
            elif code[i] == "}":
                depth -= 1
                if depth == 0:
                    ranges.append((start, i))
                    break
            i += 1
    return ranges


def _find_formatters_skip_range(code):
    """In src/core/formatters.js, skip inside translateText() where regexes match PT-BR patterns."""
    m1 = re.search(r"function\s+translateText\s*\(", code)
    m2 = re.search(r"function\s+translateAttributes\s*\(", code)
    if m1 and m2 and m2.start() > m1.start():
        return (m1.start(), m2.start())
    return None


def _classify_js_string(tokens, idx, code):
    """Determine category and whether string at tokens[idx] is user-facing or ignorable."""
    kind, val, ln, s_pos, e_pos = tokens[idx]
    prev1 = tokens[idx - 1] if idx >= 1 else None
    prev2 = tokens[idx - 2] if idx >= 2 else None
    prev3 = tokens[idx - 3] if idx >= 3 else None
    next1 = tokens[idx + 1] if idx + 1 < len(tokens) else None

    line_start = code.rfind("\n", 0, s_pos) + 1
    line_end = code.find("\n", e_pos)
    if line_end == -1:
        line_end = len(code)
    line_text = code[line_start:line_end]

    # Skip console.* calls
    if re.search(r"\bconsole\.(?:log|warn|error|debug|info)\s*\(", line_text):
        return None, False, False

    # Skip comparison operands (===, !==, ==, !=) and case labels
    if prev1 and prev1[0] == "op" and prev1[1] in ("===", "!==", "==", "!="):
        return None, False, False
    if next1 and next1[0] == "op" and next1[1] in ("===", "!==", "==", "!="):
        return None, False, False
    if prev1 and prev1[0] == "id" and prev1[1] == "case":
        return None, False, False

    # Skip object property keys (e.g. 'foo': bar) UNLESS inside a translation map
    if next1 and next1[0] == "punc" and next1[1] == ":":
        # Check it's not the middle of a ternary (prev1 == '?')
        if not (prev1 and prev1[0] == "punc" and prev1[1] == "?"):
            return None, False, False

    # Skip DOM query/matcher method calls: indexOf, includes, startsWith, endsWith, replace, match, querySelector*, closest, matches, getElementById, getAttribute, split
    if prev1 and prev1[0] == "punc" and prev1[1] == "(" and prev2 and prev2[0] == "id":
        if prev2[1] in (
            "indexOf",
            "lastIndexOf",
            "includes",
            "startsWith",
            "endsWith",
            "match",
            "search",
            "split",
            "querySelector",
            "querySelectorAll",
            "closest",
            "matches",
            "getElementById",
            "getElementsByClassName",
            "getAttribute",
            "removeAttribute",
            "hasAttribute",
            "getItem",
            "removeItem",
            "RegExp",
        ):
            return None, False, False
        # .replace('target', ...) first argument is search pattern
        if prev2[1] == "replace" and prev3 and prev3[1] == ".":
            return None, False, False

    # Check if directly wrapped in _t(...) or translateText(...)
    wrapped_t = bool(
        prev1
        and prev1[0] == "punc"
        and prev1[1] == "("
        and prev2
        and prev2[0] == "id"
        and prev2[1] in ("_t", "translateText")
    )

    # Check if concatenated with a dynamic expression (+ on left or right)
    # Note: pure static 'a' + 'b' was ALREADY folded in lex_js_tokens!
    has_left_plus = bool(prev1 and prev1[0] == "punc" and prev1[1] == "+")
    has_right_plus = bool(next1 and next1[0] == "punc" and next1[1] == "+")
    is_dynamic_concat = (has_left_plus or has_right_plus) and not wrapped_t

    if kind == "tpl_expr":
        return "template_literal_pt", wrapped_t, True

    if wrapped_t:
        return "translation_call", True, False

    # Classify context for reporting / catalog
    before_ctx = code[max(0, s_pos - 60) : s_pos]
    if re.search(r"ui\.showModal\(\s*$", before_ctx):
        cat = "modal_title"
    elif re.search(r"ui\.addNotification\(", line_text):
        cat = "notification"
    elif re.search(r"E\(\s*['\"]optgroup['\"]", line_text) and re.search(r"label\s*:\s*$", before_ctx):
        cat = "optgroup_label"
    elif re.search(r"['\"]?aria-label['\"]?\s*:\s*$", before_ctx):
        cat = "aria_label"
    elif re.search(r"\bplaceholder\s*:\s*$", before_ctx):
        cat = "placeholder"
    elif re.search(r"\btitle\s*:\s*$", before_ctx):
        cat = "title_attr"
    elif re.search(r"\b(?:confirmText|cancelText)\s*:\s*$", before_ctx):
        cat = "confirm_cancel"
    elif re.search(
        r"\b(?:desc|description|label|hint|badge|shortLabel|summary|detail|details|text|msg|message|subtitle|body|note|help|tip|warning|error)\s*:\s*$",
        before_ctx,
    ):
        cat = "obj_property"
    elif re.search(
        r"(?:\.title|\.placeholder|\.textContent|\.innerHTML|\.value|setAttribute\(\s*['\"](?:title|placeholder|aria-label|label)['\"]\s*,)\s*[+]?=?\s*$",
        before_ctx,
    ):
        cat = "dom_assign"
    elif re.search(r"\bnew\s+Error\(\s*$", before_ctx) or re.search(r"\|\|\s*$", before_ctx):
        cat = "error_fallback"
    elif prev1 and prev1[0] == "punc" and prev1[1] in ("?", ":"):
        cat = "ternary_text"
    else:
        cat = "dom_text"

    return cat, wrapped_t, is_dynamic_concat


def scan_frontend_js(formatters_rules):
    """
    Scan src/core/*.js, src/modules/*.js, and telemetry.js.
    Returns (ui_map, unwrapped_concats, telemetry_unwrapped).
    """
    ui_map = {}
    unwrapped_concats = []
    telemetry_unwrapped = []

    files_to_scan = []
    for d in (CORE_DIR, MODULES_DIR):
        if os.path.isdir(d):
            for fn in sorted(os.listdir(d)):
                if fn.endswith(".js") and not fn.startswith(".") and fn not in ("en.js", "es.js", "i18n.js"):
                    files_to_scan.append(os.path.join(d, fn))
    if os.path.isfile(TELEMETRY_FILE):
        files_to_scan.append(TELEMETRY_FILE)

    for p in files_to_scan:
        with open(p, "r", encoding="utf-8") as fh:
            code = fh.read()
        rel = os.path.relpath(p, REPO_DIR)
        is_telemetry = os.path.abspath(p) == os.path.abspath(TELEMETRY_FILE)
        is_formatters = os.path.abspath(p) == os.path.abspath(FORMATTERS_FILE)

        skip_ranges = _find_pt_only_guard_ranges(code)
        if is_formatters:
            fmt_range = _find_formatters_skip_range(code)
            if fmt_range:
                skip_ranges.append(fmt_range)

        tokens = lex_js_tokens(code)
        for idx, tok in enumerate(tokens):
            kind, val, ln, s_pos, e_pos = tok
            if kind not in ("str", "tpl_expr"):
                continue
            if any(a <= s_pos <= b for a, b in skip_ranges):
                continue

            cat, wrapped_t, is_dynamic = _classify_js_string(tokens, idx, code)
            if cat is None:
                continue

            cleaned = val.strip()
            if not cleaned:
                continue

            looks_pt = is_pt_source_text(cleaned)

            if is_telemetry:
                if wrapped_t:
                    # Only track strings that actually need translation (PT-BR or non-pure-code explicit _t)
                    if looks_pt:
                        entry = ui_map.setdefault(cleaned, {"category": cat, "files": set()})
                        entry["files"].add(rel)
                elif looks_pt:
                    telemetry_unwrapped.append((rel, ln, cleaned))
                continue

            if not looks_pt:
                continue

            if is_dynamic:
                if not handled_by_formatters_regex(val, formatters_rules):
                    unwrapped_concats.append((rel, ln, cat, cleaned))
                continue

            entry = ui_map.setdefault(cleaned, {"category": cat, "files": set()})
            entry["files"].add(rel)

    return ui_map, unwrapped_concats, telemetry_unwrapped


def scan_module_strings():
    """Backward-compatible helper returning ui_map for catalog/extract consumers."""
    rules = load_formatters_en_regexes()
    ui_map, _, _ = scan_frontend_js(rules)
    return ui_map


def _find_theme_en_skip_ranges(code):
    """
    Identify functions in ark-theme.js that guard English with an early return
    (e.g. `if (lang === 'en') return;` or `if (lang.indexOf('en') === 0) return;`).
    """
    ranges = []
    func_re = re.compile(r"^\s{2,6}([a-zA-Z0-9_]+)\s*:\s*function\s*\([^)]*\)\s*\{", re.M)
    for m in func_re.finditer(code):
        start = m.end() - 1
        depth = 0
        i = start
        n = len(code)
        while i < n:
            if code[i] == "{":
                depth += 1
            elif code[i] == "}":
                depth -= 1
                if depth == 0:
                    body = code[start : i + 1]
                    if re.search(
                        r"if\s*\(\s*(?:lang\.indexOf\(\s*['\"]en['\"]\s*\)\s*===?\s*0|isEn\b|arkLang\(\)\s*===?\s*['\"]en['\"]|lang\s*===?\s*['\"]en['\"])\s*\)\s*return\s*;",
                        body[:500],
                    ):
                        ranges.append((start, i))
                    break
            i += 1
    return ranges


def _find_multilang_dict_subblocks(code):
    """
    Detect multi-language dictionary objects like `{ en: { ... }, es: { ... }, pt: { ... } }`
    and return (non_en_ranges, en_ranges).
    """
    non_en_ranges = []
    en_ranges = []
    # Match balanced `{ ... }` for keys `en`, `es`, `pt`, `pt_br`, `'pt-br'`
    key_re = re.compile(r"(?:^|[,{\s])(['\"]?)(en|es|pt|pt_br|pt-br)\1\s*:\s*\{")
    blocks = []
    for m in key_re.finditer(code):
        lang_key = m.group(2).lower()
        start = m.end() - 1
        depth = 0
        i = start
        n = len(code)
        in_str = None
        while i < n:
            ch = code[i]
            if in_str:
                if ch == "\\":
                    i += 2
                    continue
                if ch == in_str:
                    in_str = None
                i += 1
                continue
            if ch in ("'", '"', "`"):
                in_str = ch
            elif ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    blocks.append((lang_key, start, i))
                    break
            i += 1
    has_en = any(k == "en" for k, _, _ in blocks)
    if has_en:
        for k, s, e in blocks:
            if k == "en":
                en_ranges.append((s, e))
            else:
                non_en_ranges.append((s, e))
    return non_en_ranges, en_ranges


def _find_enclosing_call_name(code, s_pos):
    """Return function name immediately enclosing position s_pos, or None."""
    before_call = code[max(0, s_pos - 1600) : s_pos]
    depth = 0
    in_str = None
    j = len(before_call) - 1
    while j >= 0:
        ch = before_call[j]
        if in_str:
            if ch == in_str and (j == 0 or before_call[j - 1] != "\\"):
                in_str = None
            j -= 1
            continue
        if ch in ("'", '"', "`"):
            in_str = ch
            j -= 1
            continue
        if ch == ")":
            depth += 1
        elif ch == "(":
            if depth == 0:
                m_fn = re.search(r"([a-zA-Z0-9_$.]+)\s*$", before_call[:j])
                return m_fn.group(1).split(".")[-1] if m_fn else None
            depth -= 1
        j -= 1
    return None


def _is_localized_theme_expr(tokens, idx, code):
    """
    Return True if string at tokens[idx] in ark-theme.js / ark-guides.js / starlink HTML
    is inside an explicit EN/ES/PT localization construct (isEn ternary, T()/arkT() helper,
    or multi-language dict {en: ..., pt: ...}).
    """
    _, val, ln, s_pos, e_pos = tokens[idx]
    stmt_start = max(0, code.rfind(";", 0, s_pos) + 1, s_pos - 600)
    stmt_end = code.find(";", e_pos)
    if stmt_end == -1:
        stmt_end = min(len(code), e_pos + 300)
    stmt = code[stmt_start : min(stmt_end, e_pos + 300)]

    # 1. Explicit ternary: `isEn ? ... : ...` or `lang === 'en' ? ... : ...`
    if re.search(r"\b(?:isEn|isEs)\s*\?", stmt):
        return True
    if re.search(r"\b(?:lang|arkLang\(\))(?:\.indexOf\(\s*['\"]en['\"]\s*\)\s*===?\s*0|\s*===?\s*['\"]en['\"])\s*\?", stmt):
        return True

    # 2. Compact i18n helper call: T(pt, en, es), arkT(...), tr(...), _t(...), t(...), pickLang(...)
    fn_name = _find_enclosing_call_name(code, s_pos)
    if fn_name in ("T", "arkT", "tr", "t", "_t", "pickLang", "i18n", "msg", "loc", "L"):
        return True

    # 3. Inline multi-language object literal on the SAME statement: { pt: '...', en: '...', es: '...' }
    if re.search(r"\ben\s*:", stmt) and re.search(r"\b(?:pt|pt_br|pt-br)\s*:", stmt):
        return True

    return False


def audit_theme_js(path):
    """Audit ark-theme.js / ark-guides.js for unlocalized PT-BR UI strings and PT leaks in EN."""
    leaks = []
    if not os.path.isfile(path):
        return leaks
    with open(path, "r", encoding="utf-8") as f:
        code = f.read()
    rel = os.path.relpath(path, REPO_DIR)
    skip_ranges = _find_theme_en_skip_ranges(code)
    non_en_ranges, en_ranges = _find_multilang_dict_subblocks(code)
    skip_ranges.extend(non_en_ranges)
    tokens = lex_js_tokens(code)

    for idx, tok in enumerate(tokens):
        kind, val, ln, s_pos, e_pos = tok
        if kind not in ("str", "tpl_expr"):
            continue
        if any(a <= s_pos <= b for a, b in en_ranges):
            cleaned_en = EN_ALLOWED_DIACRITIC_WORDS_RE.sub("", val)
            if PT_DIACRITIC_RE.search(cleaned_en) or EN_FORBIDDEN_PT_WORDS_RE.search(cleaned_en):
                leaks.append((rel, ln, f"[EN-dict PT leak] {val.strip()}"))
            continue
        if any(a <= s_pos <= b for a, b in skip_ranges):
            continue
        cat, _, _ = _classify_js_string(tokens, idx, code)
        if cat is None:
            continue
        cleaned = val.strip()
        if not is_pt_source_text(cleaned):
            continue
        # Skip pure CSS selector strings
        if CSS_SELECTOR_RE.match(cleaned) and any(ch in cleaned for ch in (".", "#", "[")):
            continue
        if _is_localized_theme_expr(tokens, idx, code):
            continue
        leaks.append((rel, ln, cleaned))
    return leaks


def audit_template_file(path):
    """Audit LuCI header.ut (ucode) and header.htm (Lua) for unlocalized PT-BR."""
    leaks = []
    if not os.path.isfile(path):
        return leaks
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()
    rel = os.path.relpath(path, REPO_DIR)

    # Strip template comments, script blocks, and style blocks preserving line numbers
    def _blank_keep_newlines(m):
        return "\n" * m.group(0).count("\n")

    clean = re.sub(r"\{#.*?#\}", _blank_keep_newlines, text, flags=re.S)
    clean = re.sub(r"<%#.*?%>", _blank_keep_newlines, clean, flags=re.S)
    clean = re.sub(r"<script\b[^>]*>.*?</script>", _blank_keep_newlines, clean, flags=re.S | re.I)
    clean = re.sub(r"<style\b[^>]*>.*?</style>", _blank_keep_newlines, clean, flags=re.S | re.I)
    # Strip logic blocks {% ... %} and <% ... %> (non-output)
    clean = re.sub(r"\{%.*?%\}", _blank_keep_newlines, clean, flags=re.S)
    clean = re.sub(r"<%[^=#].*?%>", _blank_keep_newlines, clean, flags=re.S)

    for line_no, line in enumerate(clean.splitlines(), 1):
        # Remove localized template output expressions {{ ... is_en ... }} / <%= ... is_en ... %>
        def _strip_localized_expr(m):
            expr = m.group(0)
            if re.search(r"\b(?:is_en|is_es|ark_lang|translate|_\()\b", expr):
                return ""
            return expr

        stripped = re.sub(r"\{\{.*?\}\}", _strip_localized_expr, line)
        stripped = re.sub(r"<%=.*?%>", _strip_localized_expr, stripped)
        # Inspect visible text and user-facing attributes
        for attr_m in re.finditer(r'\b(?:aria-label|title|placeholder|alt)\s*=\s*"([^"]+)"', stripped, re.I):
            aval = attr_m.group(1).strip()
            if is_pt_source_text(aval):
                leaks.append((rel, line_no, f"attr={aval!r}"))
        text_only = re.sub(r"<[^>]+>", " ", stripped)
        text_only = re.sub(r"&[a-zA-Z0-9#]+;", " ", text_only).strip()
        if text_only and is_pt_source_text(text_only):
            leaks.append((rel, line_no, text_only))
    return leaks


def audit_starlink_html(path):
    """Audit standalone root/www/starlink/index.html for unlocalized PT-BR UI."""
    leaks = []
    if not os.path.isfile(path):
        return leaks
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()
    rel = os.path.relpath(path, REPO_DIR)

    # Check if page has runtime EN localization support
    has_i18n_engine = bool(
        re.search(
            r"\b(?:isEn|navigator\.language|ARK_I18N|I18N|data-i18n|applyI18n|setLang|detectLang|STRINGS\s*=\s*\{)\b",
            text,
        )
        and re.search(r"(?:['\"]en['\"]|\ben\s*:\s*\{)", text)
    )

    # 1. Check inline <script> blocks using JS lexer + multi-lang dict/helper awareness
    for sm in re.finditer(r"<script\b[^>]*>(.*?)</script>", text, flags=re.S | re.I):
        script_code = sm.group(1)
        base_line = text[: sm.start(1)].count("\n")
        non_en_ranges, en_ranges = _find_multilang_dict_subblocks(script_code)
        tokens = lex_js_tokens(script_code)
        for idx, tok in enumerate(tokens):
            kind, val, ln, s_pos, e_pos = tok
            if kind not in ("str", "tpl_expr"):
                continue
            if any(a <= s_pos <= b for a, b in en_ranges):
                cleaned_en = EN_ALLOWED_DIACRITIC_WORDS_RE.sub("", val)
                if PT_DIACRITIC_RE.search(cleaned_en) or EN_FORBIDDEN_PT_WORDS_RE.search(cleaned_en):
                    leaks.append((rel, base_line + ln, f"[EN-dict PT leak] {val.strip()}"))
                continue
            if has_i18n_engine and any(a <= s_pos <= b for a, b in non_en_ranges):
                continue
            cat, _, _ = _classify_js_string(tokens, idx, script_code)
            if cat is None:
                continue
            cleaned = val.strip()
            if not is_pt_source_text(cleaned):
                continue
            if has_i18n_engine and _is_localized_theme_expr(tokens, idx, script_code):
                continue
            leaks.append((rel, base_line + ln, cleaned))

    # 2. If page has NO i18n engine at all, also flag static PT-BR HTML elements
    if not has_i18n_engine:
        def _blank_nl(m):
            return "\n" * m.group(0).count("\n")

        html_only = re.sub(r"<script\b[^>]*>.*?</script>", _blank_nl, text, flags=re.S | re.I)
        html_only = re.sub(r"<style\b[^>]*>.*?</style>", _blank_nl, html_only, flags=re.S | re.I)
        html_only = re.sub(r"<!--.*?-->", _blank_nl, html_only, flags=re.S)
        for line_no, line in enumerate(html_only.splitlines(), 1):
            text_only = re.sub(r"<[^>]+>", " ", line)
            text_only = re.sub(r"&[a-zA-Z0-9#]+;", " ", text_only).strip()
            if text_only and is_pt_source_text(text_only):
                leaks.append((rel, line_no, text_only))

    return leaks


def export_missing_json(missing_items, output_path):
    export_data = {
        "description": "ARK Router - Lote de Traduções Pendentes para Pré-Release",
        "pending_count": len(missing_items),
        "strings": {},
    }
    for text, info in sorted(missing_items.items()):
        export_data["strings"][text] = {
            "en": "",
            "es": "",
            "category": info["category"],
            "files": sorted(list(info["files"])),
        }

    os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)
    with open(output_path, "w", encoding="utf-8") as f:
        json.dump(export_data, f, ensure_ascii=False, indent=2)

    print(f"\n[OK] {len(missing_items)} strings pendentes exportadas para: {output_path}")
    print("Preencha os valores de 'en' e 'es' no lote e integre em po/{en,es,pt-br}/ark.po.")


def generate_catalog_markdown(ui_map, en_entries, es_entries, output_path):
    categories = {}
    for text, info in ui_map.items():
        cat = info["category"]
        categories.setdefault(cat, []).append((text, info))

    lines = [
        "# Catálogo Automatizado de Strings Visíveis de Interface (ARK Router)",
        "",
        f"- **Total de strings rastreadas na UI**: {len(ui_map)}",
        f"- **Chaves cadastradas em Inglês (EN)**: {len(en_entries)}",
        f"- **Chaves cadastradas em Espanhol (ES)**: {len(es_entries)}",
        "",
        "## Distribuição por Categoria de Componente",
        "",
        "| Categoria | Descrição | Ocorrências | Cobertura EN | Cobertura ES |",
        "|---|---|---|---|---|",
    ]

    cat_desc = {
        "translation_call": "Chamadas diretas `_t(...)` / `translateText(...)`",
        "modal_title": "Títulos de Janelas Modais (`ui.showModal`)",
        "notification": "Notificações Flutuantes (`ui.addNotification`)",
        "optgroup_label": "Grupos de Seleção (`<optgroup label>`)",
        "title_attr": "Atributos de Dica / Hover (`title`)",
        "aria_label": "Acessibilidade (`aria-label`)",
        "placeholder": "Textos de Entrada (`placeholder`)",
        "confirm_cancel": "Botões de Confirmação / Cancelamento",
        "obj_property": "Propriedades de Descrição / Rótulo (`desc`, `label`, `hint`, `badge`)",
        "dom_assign": "Atribuições DOM Diretas (`.title`, `.placeholder`, `.textContent`)",
        "error_fallback": "Mensagens de Erro (`new Error` / fallback)",
        "ternary_text": "Expressões Ternárias (`? ... : ...`)",
        "dom_text": "Elementos DOM e Helpers (`E(...)`, `field()`, `ezField()`)",
    }

    for cat, items in sorted(categories.items()):
        desc = cat_desc.get(cat, cat)
        cov_en = sum(1 for t, _ in items if lookup_in_po(t, en_entries, require_non_identity_pt=True))
        cov_es = sum(1 for t, _ in items if lookup_in_po(t, es_entries, require_non_identity_pt=False))
        pct_en = (cov_en / len(items)) * 100 if items else 100.0
        pct_es = (cov_es / len(items)) * 100 if items else 100.0
        lines.append(
            f"| `{cat}` | {desc} | {len(items)} | {cov_en}/{len(items)} ({pct_en:.1f}%) | {cov_es}/{len(items)} ({pct_es:.1f}%) |"
        )

    lines.append("")
    lines.append("---")
    lines.append("*Gerado automaticamente por `scripts/audit_i18n.py --catalog`.*")

    os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)
    with open(output_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")

    print(f"\n[OK] Catálogo de i18n gerado em: {output_path}")


def _print_issue_list(header, items, formatter, max_show):
    print(f"\n[FALHA] {header} ({len(items)}):", file=sys.stderr)
    limit = len(items) if max_show <= 0 else min(len(items), max_show)
    for item in items[:limit]:
        print(f"  - {formatter(item)}", file=sys.stderr)
    if len(items) > limit:
        print(f"  ... e mais {len(items) - limit} ocorrência(s).", file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description="ARK Router i18n Auditor & Pre-Release Pipeline")
    parser.add_argument(
        "--strict",
        action="store_true",
        help="Falha também em caso de assimetria entre os catálogos PO (EN, ES, PT-BR)",
    )
    parser.add_argument(
        "--extract",
        nargs="?",
        const="docs/missing_i18n.json",
        default=None,
        help="Exporta strings pendentes para JSON pronto para tradução em lote",
    )
    parser.add_argument(
        "--catalog",
        nargs="?",
        const="docs/I18N_CATALOG_SUMMARY.md",
        default=None,
        help="Gera relatório Markdown com o catálogo de strings de UI",
    )
    parser.add_argument(
        "--verbose",
        "-v",
        action="store_true",
        help="Exibe todas as pendências sem truncamento",
    )
    args = parser.parse_args()
    max_show = 0 if args.verbose else 12

    catalogs = load_po_catalogs()
    en_cat = catalogs["en"]
    es_cat = catalogs["es"]
    pt_cat = catalogs["pt-br"]
    en_entries = en_cat["entries"]
    es_entries = es_cat["entries"]
    pt_entries = pt_cat["entries"]

    formatters_rules = load_formatters_en_regexes()
    es_formatters_rules = load_formatters_block_regexes("es")
    pt_norm_rules = load_formatters_block_regexes("ptCore")
    ui_map, unwrapped_concats, telemetry_unwrapped = scan_frontend_js(formatters_rules)

    theme_leaks = audit_theme_js(ARK_THEME_FILE)
    guides_leaks = audit_theme_js(ARK_GUIDES_FILE)
    template_leaks = audit_template_file(HEADER_UT_FILE) + audit_template_file(HEADER_HTM_FILE)
    starlink_leaks = audit_starlink_html(STARLINK_HTML_FILE)
    backend_leaks, backend_ui_count = scan_backend_ui_strings(
        en_entries, es_entries, formatters_rules, es_formatters_rules, pt_norm_rules
    )

    print("=" * 68)
    print("ARK ROUTER: AUDITORIA DE INTERNACIONALIZAÇÃO (i18n)")
    print("=" * 68)
    print(f"  Chaves PO: EN={len(en_entries)} | ES={len(es_entries)} | PT-BR={len(pt_entries)}")
    print(f"  Strings visíveis rastreadas no código JS: {len(ui_map)}")
    print(f"  Strings UI de backend auditadas: {backend_ui_count}")

    # 1. PO structural & EN quality checks
    po_syntax_all = []
    po_dups_all = []
    po_empty_all = []
    po_fuzzy_all = []
    for lang in ("en", "es", "pt-br"):
        c = catalogs[lang]
        for ln, err, snippet in c["syntax_errors"]:
            po_syntax_all.append((lang, ln, err, snippet))
        for ln, prev_ln, key in c["duplicates"]:
            po_dups_all.append((lang, ln, prev_ln, key))
        if lang in ("en", "es"):
            for ln, key in c["empty"]:
                po_empty_all.append((lang, ln, key))
            for ln, key in c["fuzzy"]:
                po_fuzzy_all.append((lang, ln, key))

    en_untranslated = []
    en_portunglish = []
    en_suffix = []
    en_truncated = []
    for key, (val, ln) in en_entries.items():
        issue = is_en_translation_pt_leak(key, val)
        if not issue:
            continue
        kind, reason = issue
        if kind == "en_untranslated_pt":
            en_untranslated.append((ln, key))
        elif kind == "en_portunglish":
            en_portunglish.append((ln, key, val, reason))
        elif kind == "en_suffix_artifact":
            en_suffix.append((ln, key, val))
        elif kind == "en_truncated":
            en_truncated.append((ln, key, val, reason))

    po_placeholder_all = []
    po_html_all = []
    for lang in ("en", "es"):
        ph_bad, html_bad = check_po_parity_artifacts(catalogs[lang]["entries"])
        for ln, k_ph, v_ph, key, val in ph_bad:
            po_placeholder_all.append((lang, ln, k_ph, v_ph, key, val))
        for ln, k_html, v_html, key, val in html_bad:
            po_html_all.append((lang, ln, k_html, v_html, key, val))

    # 2. Frontend UI coverage against PO
    missing_en = {}
    missing_es = {}
    for s, info in ui_map.items():
        if not lookup_in_po(s, en_entries, require_non_identity_pt=True):
            missing_en[s] = info
        if not lookup_in_po(s, es_entries, require_non_identity_pt=False):
            missing_es[s] = info

    # 3. PO parity checks
    en_keys = set(en_entries.keys())
    es_keys = set(es_entries.keys())
    pt_keys = set(pt_entries.keys())
    diff_en_es = en_keys.symmetric_difference(es_keys)
    diff_en_pt = en_keys.symmetric_difference(pt_keys) if pt_keys else set()

    if args.catalog:
        cat_file = os.path.join(REPO_DIR, args.catalog) if not os.path.isabs(args.catalog) else args.catalog
        generate_catalog_markdown(ui_map, en_entries, es_entries, cat_file)

    if args.extract:
        missing_all = {**missing_en, **missing_es}
        ext_file = os.path.join(REPO_DIR, args.extract) if not os.path.isabs(args.extract) else args.extract
        export_missing_json(missing_all, ext_file)

    errors = 0

    if po_syntax_all:
        _print_issue_list(
            "Erros de sintaxe em arquivos .po (aspas não escapadas / malformadas)",
            po_syntax_all,
            lambda x: f"po/{x[0]}/ark.po:{x[1]} ({x[2]}): {x[3]}",
            max_show,
        )
        errors += len(po_syntax_all)

    if po_dups_all:
        _print_issue_list(
            "Chaves msgid duplicadas em arquivos .po",
            po_dups_all,
            lambda x: f"po/{x[0]}/ark.po:{x[1]} (anterior L{x[2]}): {x[3][:85]!r}",
            max_show,
        )
        errors += len(po_dups_all)

    if po_empty_all:
        _print_issue_list(
            "Entradas com msgstr vazio em po/{en,es}/ark.po",
            po_empty_all,
            lambda x: f"po/{x[0]}/ark.po:{x[1]}: {x[2][:85]!r}",
            max_show,
        )
        errors += len(po_empty_all)

    if po_fuzzy_all:
        _print_issue_list(
            "Entradas marcadas como fuzzy em po/{en,es}/ark.po",
            po_fuzzy_all,
            lambda x: f"po/{x[0]}/ark.po:{x[1]}: {x[2][:85]!r}",
            max_show,
        )
        errors += len(po_fuzzy_all)

    if en_untranslated:
        _print_issue_list(
            "Entradas PT-BR não traduzidas em po/en/ark.po (msgstr == msgid)",
            en_untranslated,
            lambda x: f"po/en/ark.po:{x[0]}: {x[1][:90]!r}",
            max_show,
        )
        errors += len(en_untranslated)

    if en_portunglish:
        _print_issue_list(
            "Vazamento de PT/ES (Portunglish / acentos) em po/en/ark.po",
            en_portunglish,
            lambda x: f"po/en/ark.po:{x[0]} ({x[3]}): {x[2][:90]!r}",
            max_show,
        )
        errors += len(en_portunglish)

    if en_suffix:
        _print_issue_list(
            "Artefatos com sufixo '(EN)' em po/en/ark.po",
            en_suffix,
            lambda x: f"po/en/ark.po:{x[0]}: {x[2][:90]!r}",
            max_show,
        )
        errors += len(en_suffix)

    if en_truncated:
        _print_issue_list(
            "Frases EN truncadas (apóstrofo/corte) em po/en/ark.po",
            en_truncated,
            lambda x: f"po/en/ark.po:{x[0]} ({x[3]}): {x[1][:50]!r} => {x[2]!r}",
            max_show,
        )
        errors += len(en_truncated)

    if po_placeholder_all:
        _print_issue_list(
            "Divergência de placeholders (%s/%d/{0}) entre msgid e msgstr em po/{en,es}/ark.po",
            po_placeholder_all,
            lambda x: f"po/{x[0]}/ark.po:{x[1]} (msgid={x[2]} vs msgstr={x[3]}): {x[4][:60]!r} => {x[5][:60]!r}",
            max_show,
        )
        errors += len(po_placeholder_all)

    if po_html_all:
        _print_issue_list(
            "Divergência de tags HTML entre msgid e msgstr em po/{en,es}/ark.po",
            po_html_all,
            lambda x: f"po/{x[0]}/ark.po:{x[1]} (msgid={x[2]} vs msgstr={x[3]}): {x[4][:60]!r} => {x[5][:60]!r}",
            max_show,
        )
        errors += len(po_html_all)

    if missing_en:
        items = [(k, v) for k, v in sorted(missing_en.items())]
        _print_issue_list(
            "Strings visíveis JS sem tradução efetiva em Inglês (EN)",
            items,
            lambda x: f"{x[0][:90]!r} ({x[1]['category']} em {', '.join(sorted(x[1]['files']))})",
            max_show,
        )
        errors += len(missing_en)

    if missing_es:
        items = [(k, v) for k, v in sorted(missing_es.items())]
        _print_issue_list(
            "Strings visíveis JS sem tradução em Espanhol (ES)",
            items,
            lambda x: f"{x[0][:90]!r} ({x[1]['category']} em {', '.join(sorted(x[1]['files']))})",
            max_show,
        )
        errors += len(missing_es)

    if unwrapped_concats:
        _print_issue_list(
            "Concatenações / template literals PT-BR sem _t() (invisíveis ao translateTree)",
            unwrapped_concats,
            lambda x: f"{x[0]}:{x[1]} [{x[2]}] {x[3][:90]!r}",
            max_show,
        )
        errors += len(unwrapped_concats)

    if telemetry_unwrapped:
        _print_issue_list(
            "Strings PT-BR sem _t() em telemetry.js (view sem translateTree)",
            telemetry_unwrapped,
            lambda x: f"{x[0]}:{x[1]}: {x[2][:90]!r}",
            max_show,
        )
        errors += len(telemetry_unwrapped)

    if theme_leaks:
        _print_issue_list(
            "Strings PT-BR sem localização em ark-theme.js",
            theme_leaks,
            lambda x: f"{x[0]}:{x[1]}: {x[2][:90]!r}",
            max_show,
        )
        errors += len(theme_leaks)

    if guides_leaks:
        _print_issue_list(
            "Strings PT-BR sem localização em ark-guides.js",
            guides_leaks,
            lambda x: f"{x[0]}:{x[1]}: {x[2][:90]!r}",
            max_show,
        )
        errors += len(guides_leaks)

    if template_leaks:
        _print_issue_list(
            "Strings PT-BR sem localização em templates LuCI (header.ut / header.htm)",
            template_leaks,
            lambda x: f"{x[0]}:{x[1]}: {x[2][:90]}",
            max_show,
        )
        errors += len(template_leaks)

    if starlink_leaks:
        _print_issue_list(
            "Strings PT-BR sem localização em root/www/starlink/index.html",
            starlink_leaks,
            lambda x: f"{x[0]}:{x[1]}: {x[2][:90]!r}",
            max_show,
        )
        errors += len(starlink_leaks)

    if backend_leaks:
        _print_issue_list(
            "Strings UI do backend sem cobertura EN/ES em PO ou formatters.js",
            backend_leaks,
            lambda x: f"{x[0]}:{x[1]} [{x[2]}|miss={x[3]}] {x[4][:85]!r}",
            max_show,
        )
        errors += len(backend_leaks)

    if diff_en_es:
        label = "FALHA" if args.strict else "AVISO"
        print(
            f"\n[{label}] {len(diff_en_es)} chaves com assimetria entre po/en/ark.po e po/es/ark.po:",
            file=sys.stderr,
        )
        for s in sorted(diff_en_es)[:5]:
            print(f"  - {s[:90]!r}", file=sys.stderr)
        if args.strict:
            errors += len(diff_en_es)

    if diff_en_pt:
        label = "FALHA" if args.strict else "AVISO"
        print(
            f"\n[{label}] {len(diff_en_pt)} chaves com assimetria entre po/en/ark.po e po/pt-br/ark.po:",
            file=sys.stderr,
        )
        for s in sorted(diff_en_pt)[:5]:
            print(f"  - {s[:90]!r}", file=sys.stderr)
        if args.strict:
            errors += len(diff_en_pt)

    if errors > 0:
        print(f"\nERRO: Auditoria de i18n reprovada com {errors} pendência(s)!", file=sys.stderr)
        print(
            "Dica: execute 'python3 scripts/audit_i18n.py --extract' para gerar o lote JSON de traduções pendentes.",
            file=sys.stderr,
        )
        sys.exit(1)

    print("\n✓ Auditoria i18n: 100% de cobertura e qualidade nos 3 idiomas (PT-BR, EN, ES) aprovada!")
    sys.exit(0)


if __name__ == "__main__":
    main()
