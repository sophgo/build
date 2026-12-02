#!/usr/bin/env python3
# User Guide
#   python mmap_diagram.py memmap.py cvi_board_memmap.html
#
# 读取 memmap.py（走与 mmap_conv.py 相同的 importlib + MemoryMap() 流程，
# 因此 .config 覆盖已经生效）。
#
# 产出一张自包含的内存布局图，包含三部分：
#   1) 全址 Gantt 图   —— 按地址轴画条，标出 交叠/嵌套/别名
#   2) 低地址栈放大图  —— 0~LOWZOOM_END 放大，方便看底部小区
#   3) 全部区域明细表  —— 逐行镜像 cvi_board_memmap.h 的符号清单（同名同序）
#
# 明细表刻意复用 mmap_conv.py 生成 .h 的那套枚举规则（dir(MemoryMap) 过滤 +
# CVIMMAP_ 前缀），保证与 .h 一行不差；Gantt 图只画其中“有地址”的符号。
import sys
import os
import math
import html
import importlib.util
import argparse
import datetime

SIZE_1M = 0x100000

# 低地址放大插图的地址上限
LOWZOOM_END = 16 * SIZE_1M

# ---- 与 mmap_conv.py 保持一致：只有这些符号不加 CVIMMAP_ 前缀 ----
MEMMAP_PREFIX = "CVIMMAP_"
NO_PREFIX_FALLBACK = ["CONFIG_SYS_TEXT_BASE"]

# ---- Gantt 作图相关 ----
# 地址型符号：_ADDR 结尾，或 _BASE 结尾（如 CONFIG_SYS_TEXT_BASE），
# 或 _BAK 结尾（如 SHARE_PARAM_ADDR_BAK，mmap_conv 里是独立符号）
ADDR_SUFFIXES = ("_ADDR", "_BASE", "_BAK")
# 整块 DRAM 的“视图”符号（按去掉前缀/后缀的 base 名匹配），当背景，不参与判定
VIEW_ONLY = {"KERNEL_MEMORY", "DRAM"}
# 缺 _SIZE 的地址型符号 → 兜底显示长度（仅作图占位，不改真实值）
SIZE_FALLBACK = {"CVIMMAP_CONFIG_SYS_TEXT": 0x100000,
                 "CVIMMAP_MONITOR": 0x4000,
                 "CVIMMAP_PQBIN": 0x1000,
                 "CVIMMAP_SHARE_PARAM_ADDR_BAK": 0x100000}


def load_memory_map(map_file_path):
    if not os.path.isfile(map_file_path):
        raise FileNotFoundError("[%s] does not exist." % map_file_path)
    spec = importlib.util.spec_from_file_location("mmap_module", map_file_path)
    module = importlib.util.module_from_spec(spec)
    sys.modules["mmap_module"] = module
    spec.loader.exec_module(module)
    mm = getattr(module, "MemoryMap", None)
    if mm is None:
        raise ImportError("class 'MemoryMap' not found in [%s]" % map_file_path)
    _ = mm()  # run __init__ so .config overrides apply
    return mm


def _int(v):
    return int(math.floor(v)) if isinstance(v, (int, float)) else 0


def list_h_symbols(mm):
    """完全复刻 mmap_conv.py 的符号枚举 + 前缀规则，返回 [(h_name, raw_attr, value)]。"""
    no_prefix = list(getattr(mm, "_no_prefix", []) or NO_PREFIX_FALLBACK)
    out = []
    for attr in dir(mm):
        if attr.startswith("_"):
            continue
        val = getattr(mm, attr)
        if callable(val) or not isinstance(val, (int, float)):
            continue
        name = attr if attr in no_prefix else MEMMAP_PREFIX + attr
        out.append((name, attr, int(val)))
    out.sort(key=lambda x: x[0])
    return out


def _is_addr(h_name):
    return h_name.endswith(ADDR_SUFFIXES)


def _base_name(h_name):
    for s in ("_ADDR", "_BASE", "_BAK"):
        if h_name.endswith(s):
            return h_name[:-len(s)]
    return h_name


def build_regions(symbols, mm):
    """从 .h 符号清单里挑出“有地址”的那些，作为 Gantt 图的区。"""
    names = set(n for n, _, _ in symbols)
    regions = []
    for h_name, raw_attr, value in symbols:
        if not _is_addr(h_name):
            continue
        base = _base_name(h_name)
        size_key = base + "_SIZE"
        if base == "CVIMMAP_CONFIG_SYS_TEXT":
            size_key = "CVIMMAP_CONFIG_SYS_TEXT_SIZE"
        if size_key in names:
            size, size_src = int([v for n, _, v in symbols if n == size_key][0]), "exact"
        else:
            size = SIZE_FALLBACK.get(base, 0)
            size_src = "estimated" if base in SIZE_FALLBACK else "none"
        regions.append({"h_name": h_name, "name": base.replace(MEMMAP_PREFIX, ""),
                        "addr": value, "size": size, "end": value + size, "size_src": size_src})
    regions.sort(key=lambda r: (r["addr"], -r["size"], r["name"]))
    return regions


def classify(regions):
    real = [r for r in regions if r["size"] > 0 and r["name"] not in VIEW_ONLY]
    conflicts, suspects, nestings, aliases = [], [], [], []
    for i in range(len(real)):
        for j in range(i + 1, len(real)):
            a, b = real[i], real[j]
            if a["addr"] == b["addr"] and a["end"] == b["end"]:
                aliases.append((a, b))
            elif b["addr"] >= a["end"]:
                break
            elif b["end"] <= a["end"]:
                nestings.append((a, b))
            elif a["size_src"] == "estimated" or b["size_src"] == "estimated":
                suspects.append((a, b))
            else:
                conflicts.append((a, b))
    return conflicts, suspects, nestings, aliases


def fmt_size(n):
    if n == 0:
        return "0"
    if n % (1024 * 1024) == 0:
        return "%dM" % (n >> 20)
    if n % 1024 == 0:
        return "%dK" % (n >> 10)
    return "%dB" % n


def hex_off(v, dram_base):
    """与 .h 注释近似的 offset 显示。"""
    off = v - dram_base
    if off < 0:
        return "0x%08x" % v
    return "offset %.5gMiB" % (off / (1024.0 * 1024.0)) if off else "offset 0.0KiB"


PAGE_CSS = """<style>
*{box-sizing:border-box;}
body{font-family:-apple-system,"Segoe UI","PingFang SC","Microsoft YaHei",sans-serif;
 color:#333;margin:0;background:#f7f8fa;}
.wrap{max-width:1180px;margin:0 auto;padding:24px 20px 60px;}
h1{color:#1565c0;font-size:21px;margin:0 0 4px;}
h2.sec{color:#1565c0;font-size:15px;margin:24px 0 8px;border-bottom:1px solid #dbe2ea;padding-bottom:4px;}
.sub{color:#888;font-size:13px;margin-bottom:16px;}
.alert{padding:10px 14px;border-radius:0 6px 6px 0;margin:0 0 10px;font-size:13px;line-height:1.6;}
.alert ul{margin:6px 0 0;padding-left:20px;}
.alert.ok{background:#e8f5e9;border-left:3px solid #43a047;}
.alert.conflict{background:#fdecea;border-left:3px solid #e53935;}
.alert.nest{background:#fff8e1;border-left:3px solid #f9a825;}
.alert.alias{background:#e8eefc;border-left:3px solid #1565c0;}
.alert.warn{background:#fff3e0;border-left:3px solid #fb8c00;}

.gantt{background:#fff;border:1px solid #d5d9e0;border-radius:8px;padding:14px 16px 18px;
 box-shadow:0 1px 4px rgba(0,0,0,.06);margin-bottom:8px;}
.axis{display:flex;height:18px;color:#9aa0a8;font-size:11px;
 font-family:ui-monospace,Consolas,monospace;}
.axis .gut{width:196px;flex-shrink:0;}
.axis .trk{flex:1;position:relative;}
.axis .tk{position:absolute;transform:translateX(-50%);white-space:nowrap;}
.axis .tk.first{transform:none;}
.axis .tk.last{transform:translateX(-100%);}
.rows{position:relative;margin-top:6px;}
.grid{position:absolute;left:196px;right:0;top:0;bottom:0;pointer-events:none;}
.grid .gl{position:absolute;top:0;bottom:0;border-left:1px dashed #eaedf1;}
.row{display:flex;align-items:center;height:28px;}
.row:hover .name{color:#1565c0;}
.row:hover .trk{background:#f8fafd;}
.name{width:196px;flex-shrink:0;padding-right:12px;text-align:right;font-size:12px;
 font-family:ui-monospace,Consolas,monospace;color:#4a5560;white-space:nowrap;
 overflow:hidden;text-overflow:ellipsis;}
.trk{flex:1;position:relative;height:28px;}
.bar{position:absolute;top:5px;height:18px;border-radius:3px;background:#1565c0;
 display:flex;align-items:center;padding:0 5px;overflow:hidden;
 box-shadow:0 1px 2px rgba(0,0,0,.12);}
.bar span{color:#fff;font-size:10.5px;white-space:nowrap;opacity:.95;}
.bar.container{background:#eef4fd;border:1.5px dashed #90caf9;box-shadow:none;}
.bar.container span{color:#5b7aa8;}
.bar.nested{background:#00897b;}
.bar.conflict{background:#e53935;box-shadow:0 0 0 2px rgba(229,57,53,.25);}
.marker{position:absolute;top:5px;height:18px;border-radius:3px;background:#b0bec5;
 display:flex;align-items:center;padding:0 4px;box-shadow:0 1px 2px rgba(0,0,0,.1);}
.marker span{color:#fff;font-size:10px;white-space:nowrap;}
.tag{font-size:10px;padding:0 4px;border-radius:3px;margin-left:6px;vertical-align:middle;}
.tag.alias{background:#e8eefc;color:#1565c0;}
.tag.nest{background:#fff8e1;color:#b26a00;}
.tag.est{background:#eceff1;color:#607d8b;}
.legend{display:flex;gap:16px;flex-wrap:wrap;font-size:12px;color:#666;margin-top:10px;}
.legend i{display:inline-block;width:14px;height:10px;border-radius:2px;margin-right:5px;
 vertical-align:-1px;}

table{width:100%;border-collapse:collapse;background:#fff;border-radius:6px;overflow:hidden;
 box-shadow:0 1px 3px rgba(0,0,0,.07);}
th{background:#1565c0;color:#fff;font-size:12px;text-align:left;padding:7px 9px;}
td{font-size:12px;padding:5px 9px;border-bottom:1px solid #eef0f3;}
tr:last-child td{border-bottom:none;}
.mono{font-family:ui-monospace,Consolas,monospace;}
tr.row-conflict td{background:#fdecea;}
tr.row-nested td{background:#fffdf3;}
tr.row-size td{color:#5b6b7a;}
.kind{font-size:10.5px;padding:1px 5px;border-radius:3px;vertical-align:middle;}
.kind.addr{background:#e3f2fd;color:#1565c0;}
.kind.size{background:#f1f3f5;color:#607d8b;}
.kind.both{background:#e8f5e9;color:#2e7d32;}
.foot{color:#9aa0a8;font-size:12px;margin-top:18px;text-align:center;}
</style>"""


def build_rows(regions, lo, hi, containers, conflict_names, alias_names, nested_children):
    span = float(hi - lo)

    def xp(v):
        return (v - lo) / span * 100.0

    ticks = []
    for i in range(9):
        a = lo + (hi - lo) * i // 8
        cls = "tk" + (" first" if i == 0 else " last" if i == 8 else "")
        ticks.append('<div class="%s" style="left:%.4f%%">0x%08x</div>' % (cls, xp(a), a))
    grid = "".join('<div class="gl" style="left:%.4f%%"></div>' % (i * 12.5) for i in range(9))

    rows = []
    for r in regions:
        if r["end"] <= lo or r["addr"] >= hi:
            continue
        l = xp(max(r["addr"], lo))
        rr = xp(min(r["end"], hi))
        w = rr - l
        vis = max(w, 0.30)
        tip = "%s  0x%08x ~ 0x%08x  (%s)" % (r["h_name"], r["addr"], r["end"], fmt_size(r["size"]))

        if r["size"] == 0 or r["size_src"] == "estimated":
            bar = '<div class="marker" style="left:%.4f%%;width:%.4f%%" title="%s"><span>%s</span></div>' % (
                l, max(vis, 1.6), html.escape(tip), "?" if r["size"] == 0 else fmt_size(r["size"]))
        else:
            kind = "bar"
            if r["h_name"] in conflict_names:
                kind += " conflict"
            elif r["h_name"] in containers:
                kind += " container"
            elif r["h_name"] in nested_children:
                kind += " nested"
            inner = '<span>%s</span>' % fmt_size(r["size"]) if w > 4.5 else ""
            bar = '<div class="%s" style="left:%.4f%%;width:%.4f%%" title="%s">%s</div>' % (
                kind, l, vis, html.escape(tip), inner)

        note = ""
        if r["h_name"] in alias_names:
            note = '<span class="tag alias">≡%s</span>' % html.escape(",".join(
                n.replace(MEMMAP_PREFIX, "") for n in alias_names[r["h_name"]]))
        elif r["h_name"] in nested_children:
            note = '<span class="tag nest">嵌套</span>'
        elif r["size_src"] == "estimated":
            note = '<span class="tag est">尺寸估</span>'

        rows.append('<div class="row"><div class="name" title="%s">%s%s</div>'
                    '<div class="trk">%s</div></div>' % (
                        html.escape(r["name"]), html.escape(r["name"]), note, bar))

    return ('<div class="axis"><div class="gut"></div><div class="trk">%s</div></div>\n'
            '<div class="rows"><div class="grid">%s</div>\n%s\n</div>\n'
            % ("".join(ticks), grid, "\n".join(rows)))


def render(symbols, regions, orphan_sizes, dram_base, dram_size, project,
           conflicts, suspects, nestings, aliases):
    top = dram_base + dram_size

    real = [r for r in regions if r["size"] > 0 and r["name"] not in VIEW_ONLY]
    containers = set()
    for a in real:
        for b in real:
            if a["h_name"] != b["h_name"] and a["addr"] <= b["addr"] and b["end"] <= a["end"] and a["size"] > b["size"]:
                containers.add(a["h_name"])
    for r in regions:
        if r["name"] in VIEW_ONLY:
            containers.add(r["h_name"])

    conflict_names = set()
    for a, b in conflicts:
        conflict_names.update([a["h_name"], b["h_name"]])
    alias_names = {}
    for a, b in aliases:
        alias_names.setdefault(a["h_name"], []).append(b["h_name"])
        alias_names.setdefault(b["h_name"], []).append(a["h_name"])
    nested_children = set(b["h_name"] for _, b in nestings)

    full = build_rows(regions, dram_base, top, containers, conflict_names, alias_names, nested_children)
    zoom = build_rows(regions, dram_base, min(dram_base + LOWZOOM_END, top),
                      containers, conflict_names, alias_names, nested_children)

    warn = []
    if conflicts:
        warn.append('<div class="alert conflict"><strong>检测到 %d 处交叠（需要处理）</strong><ul>%s</ul></div>' % (
            len(conflicts),
            "".join("<li>%s 与 %s 部分交叠：0x%x~0x%x vs 0x%x~0x%x</li>" % (
                html.escape(a["name"]), html.escape(b["name"]), a["addr"], a["end"], b["addr"], b["end"])
                for a, b in conflicts)))
    if suspects:
        warn.append('<div class="alert warn"><strong>%d 处疑似交叠（取决于估算尺寸，建议补 _SIZE 确认）</strong><ul>%s</ul></div>' % (
            len(suspects),
            "".join("<li>%s（尺寸估）与 %s：0x%x~0x%x vs 0x%x~0x%x</li>" % (
                html.escape(a["name"]), html.escape(b["name"]), a["addr"], a["end"], b["addr"], b["end"])
                for a, b in suspects)))
    if nestings:
        warn.append('<div class="alert nest"><strong>%d 处嵌套（通常正常，请确认是否符合预期）</strong><ul>%s</ul></div>' % (
            len(nestings),
            "".join("<li>%s 落在 %s 内：0x%x~0x%x ⊆ 0x%x~0x%x</li>" % (
                html.escape(b["name"]), html.escape(a["name"]), b["addr"], b["end"], a["addr"], a["end"])
                for a, b in nestings)))
    if aliases:
        warn.append('<div class="alert alias"><strong>%d 组别名（同一区间，多个名字）</strong><ul>%s</ul></div>' % (
            len(aliases),
            "".join("<li>%s ≡ %s (0x%x~0x%x)</li>" % (
                html.escape(a["name"]), html.escape(b["name"]), a["addr"], a["end"])
                for a, b in aliases)))
    if not warn:
        warn.append('<div class="alert ok">未发现交叠，布局自洽。</div>')

    # ---- 明细表：逐行镜像 .h 全部符号（同名同序同值）----
    addr_by_region = {r["h_name"]: r for r in regions}
    trows = []
    for h_name, raw_attr, value in symbols:
        # 判断该符号在图上如何呈现
        if h_name in addr_by_region:
            r = addr_by_region[h_name]
            end = r["end"]
            kind = '<span class="kind addr">地址</span>'
            cls = ""
            if h_name in conflict_names:
                cls = ' class="row-conflict"'
            elif h_name in nested_children:
                cls = ' class="row-nested"'
            size_note = ""
            if r["size_src"] == "estimated":
                size_note = ' <span class="tag est">尺寸估</span>'
            elif r["size"] == 0:
                size_note = ' <span class="tag est">尺寸未知</span>'
            trows.append("<tr%s><td class='mono'>%s</td><td>%s</td>"
                         "<td class='mono'>0x%08x</td><td class='mono'>0x%08x</td>"
                         "<td>%s</td><td class='mono'>%s</td><td>%s%s</td></tr>" % (
                             cls, html.escape(h_name), kind, value,
                             end if h_name in addr_by_region else value,
                             fmt_size(r["size"]), ("0x%x" % value),
                             html.escape(hex_off(value, dram_base)), size_note))
        elif h_name.endswith("_SIZE"):
            trows.append("<tr class='row-size'><td class='mono'>%s</td>"
                         "<td><span class='kind size'>尺寸</span></td>"
                         "<td class='mono'>-</td><td class='mono'>-</td>"
                         "<td>%s</td><td class='mono'>0x%x</td><td>%s</td></tr>" % (
                             html.escape(h_name), fmt_size(value), value,
                             html.escape(hex_off(value, dram_base))))
        else:
            trows.append("<tr class='row-size'><td class='mono'>%s</td>"
                         "<td><span class='kind both'>常量</span></td>"
                         "<td class='mono'>-</td><td class='mono'>-</td>"
                         "<td>%s</td><td class='mono'>0x%x</td><td>%s</td></tr>" % (
                             html.escape(h_name), fmt_size(value), value,
                             html.escape(hex_off(value, dram_base))))

    today = datetime.date.today().isoformat()
    return (
        '<!DOCTYPE html>\n<html lang="zh-CN"><head><meta charset="UTF-8">\n'
        '<meta name="viewport" content="width=device-width, initial-scale=1.0">\n'
        '<title>%s 内存布局框图</title>\n%s\n</head>\n<body><div class="wrap">\n'
        '<h1>%s 内存布局框图</h1>\n'
        '<div class="sub">DRAM 0x%08x ~ 0x%08x （%s） · 地址沿 X 轴递增 · 生成于 %s</div>\n'
        '%s\n'
        '<div class="gantt">%s'
        ' <div class="legend">'
        '<span><i style="background:#1565c0"></i>普通区</span>'
        '<span><i style="background:#eef4fd;border:1.5px dashed #90caf9"></i>容器区（含子区）</span>'
        '<span><i style="background:#00897b"></i>子区（嵌套）</span>'
        '<span><i style="background:#e53935"></i>交叠冲突</span>'
        '<span><i style="background:#b0bec5"></i>零尺寸/尺寸未知</span>'
        '</div>\n</div>\n'
        '<h2 class="sec">▸ 低地址栈放大（0x%08x ~ 0x%08x）</h2>\n'
        '<div class="gantt">%s</div>\n'
        '<h2 class="sec">▸ 全部区域明细（镜像 cvi_board_memmap.h，共 %d 个符号）</h2>\n'
        '<table>\n'
        ' <tr><th>宏名</th><th>类型</th><th>起始</th><th>结束</th><th>大小</th><th>值(hex)</th><th>offset</th></tr>\n%s\n'
        '</table>\n'
        '<div class="foot">由 mmap_diagram.py 生成 · 打开本文件即可直观检查内存是否交叠</div>\n'
        '</div></body></html>\n'
    ) % (html.escape(project), PAGE_CSS, html.escape(project),
         dram_base, top, fmt_size(dram_size), today,
         "".join(warn), full,
         dram_base, min(dram_base + LOWZOOM_END, top), zoom,
         len(symbols), "\n".join(trows))


def main():
    parser = argparse.ArgumentParser(description="Render memmap.py to an HTML layout diagram")
    parser.add_argument("MAP_FILE", type=str)
    parser.add_argument("OUTPUT", type=str)
    args = parser.parse_args()

    mm = load_memory_map(args.MAP_FILE)
    symbols = list_h_symbols(mm)
    regions = build_regions(symbols, mm)
    conflicts, suspects, nestings, aliases = classify(regions)

    dram_base = _int(getattr(mm, "DRAM_BASE", 0x80000000))
    dram_size = _int(getattr(mm, "DRAM_SIZE", 0))
    project = os.environ.get("PROJECT_FULLNAME", "") or os.path.splitext(os.path.basename(args.MAP_FILE))[0]

    doc = render(symbols, regions, [], dram_base, dram_size, project,
                 conflicts, suspects, nestings, aliases)
    out_path = os.path.abspath(args.OUTPUT)
    d = os.path.dirname(out_path)
    if d:
        os.makedirs(d, exist_ok=True)
    with open(out_path, "w") as fp:
        fp.write(doc)

    print("Generated %s (%d symbols mirrored from .h)" % (out_path, len(symbols)))
    if conflicts:
        print("!! %d overlap(s) detected:" % len(conflicts))
        for a, b in conflicts:
            print("   %s 0x%x~0x%x  vs  %s 0x%x~0x%x" % (
                a["name"], a["addr"], a["end"], b["name"], b["addr"], b["end"]))
    for a, b in suspects:
        print("?? suspect(estimated size): %s vs %s" % (a["name"], b["name"]))


if __name__ == "__main__":
    main()
