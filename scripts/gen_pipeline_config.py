#!/usr/bin/env python3
# PYTHON_ARGCOMPLETE_OK

import os
from pathlib import Path

import build_helper


TOP_DIR = os.getenv("TOP_DIR") or str(Path(__file__).resolve().parent.parent.parent)
CONFIG_PATH = os.path.join(Path(__file__).resolve().parent.parent, ".config")


def _kconfig_str(name, default=""):
    """Read a string symbol from build/.config without a kconfig round-trip."""
    try:
        with open(CONFIG_PATH, "r", encoding="utf-8") as fp:
            for line in fp:
                if line.startswith(name + "="):
                    return line.split("=", 1)[1].strip().strip('"')
    except OSError:
        pass
    return default


# Scenario B customization pipelines now live with the RT-Thread solution:
#   rt-thread/cvi_rtt/solutions/<solution>/customization/{normboot,fastboot}/
# The old cvi_alios tree is gone.
RTT_SOLUTION = _kconfig_str("CONFIG_RTT_SOLUTION", "c906l_media")
RTT_CUSTOMIZATION = os.path.join(TOP_DIR, "rt-thread/cvi_rtt/solutions", RTT_SOLUTION, "customization")
NORM_PATH = os.path.join(RTT_CUSTOMIZATION, "normboot") + "/"
FAST_PATH = os.path.join(RTT_CUSTOMIZATION, "fastboot") + "/"
PIPELINE_KCONFIG_PATH = build_helper.PIPELINE_KCONFIG_PATH


KCONFIG_TMPL = """choice
    prompt "RT-Thread scenario B customization pipeline"
{default_lines}
    depends on RTOS_SCENARIO_B

{config_blocks}
endchoice

config RTB_CUSTOMIZATION_PIPELINE
    string
{selected_defaults}
    help
      Name of the selected pipeline as a string macro.
"""


def find_pipelines(base_path):
    """search direcotries contains customization pipeline"""
    pipelines = []
    if os.path.exists(base_path):
        for item in os.listdir(base_path):
            item_path = os.path.join(base_path, item)
            if os.path.isdir(item_path) and os.path.exists(os.path.join(item_path, "package.yaml.turnkey")):
                pipelines.append(item)
    return sorted(pipelines)


def generate_kconfig():
    """generate Kconfig"""
    norm_pipelines = find_pipelines(NORM_PATH)
    fast_pipelines = find_pipelines(FAST_PATH)

    default_lines = []
    if norm_pipelines:
        default_lines.append(
            '    default {} if RTB_NORMAL'.format(
                norm_pipelines[0].upper().replace('-', '_')))
    if fast_pipelines:
        default_lines.append(
            '    default {} if RTB_FAST'.format(
                fast_pipelines[0].upper().replace('-', '_')))

    config_blocks = []
    selected_defaults = []

    for pipeline in norm_pipelines:
        config_name = pipeline.upper().replace('-', '_')
        config_blocks.append(
            'config {}\n    bool "{} pipeline"\n    depends on RTB_NORMAL\n    help\n      Select pipeline for {} project.\n'.format(
                config_name, pipeline, pipeline))
        selected_defaults.append(
            '    default "{}" if {}'.format(
                pipeline, config_name))

    for pipeline in fast_pipelines:
        config_name = pipeline.upper().replace('-', '_')
        config_blocks.append(
            'config {}\n    bool "{} pipeline"\n    depends on RTB_FAST\n    help\n      Select pipeline for {} project.\n'.format(
                config_name, pipeline, pipeline))
        selected_defaults.append(
            '    default "{}" if {}'.format(
                pipeline, config_name))

    kconfig_content = KCONFIG_TMPL.format(
        default_lines = '\n'.join(default_lines),
        config_blocks = '\n'.join(config_blocks),
        selected_defaults = '\n'.join(selected_defaults)
    )

    return kconfig_content


def main():
    if not find_pipelines(NORM_PATH) and not find_pipelines(FAST_PATH):
        kconfig_content = "# No scenario B customization pipelines found.\n"
    else:
        kconfig_content = generate_kconfig()

    with open(PIPELINE_KCONFIG_PATH, "w") as fp:
        fp.write(kconfig_content)


if __name__ == "__main__":
    main()
