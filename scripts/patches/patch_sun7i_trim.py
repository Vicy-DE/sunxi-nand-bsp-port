#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Trim sun7i.h to match the proven CT_NandBoot u-boot config:
#  - disable the display driver (no DRV_DISP_Init; shrinks the 4MB BSS)
#  - use CONFIG_ENV_IS_NOWHERE (proven build has no env_sunxi_flash -> no env crash)
import sys
import os
WORKDIR = os.environ.get("WORKDIR", os.path.expanduser("~"))
f = os.path.join(WORKDIR, "bsp-src/bootloader/u-boot-2011.09/include/configs/sun7i.h")
s = open(f).read()
orig = s

def disable(macro):
    global s
    # comment out the "#define <macro>" occurrence (keep any trailing comment valid)
    needle = "#define " + macro
    if needle in s:
        s = s.replace(needle, "/* trimmed: #define " + macro + " */ //", 1)
        return True
    return False

changed = []
for m in ["CONFIG_SUN7I_DISPLAY", "CONFIG_ENV_IS_IN_MMC", "CONFIG_ENV_IS_IN_NAND_SUNXI"]:
    changed.append((m, disable(m)))

# add CONFIG_ENV_IS_NOWHERE before the final #endif (matches the lean stock build)
if "CONFIG_ENV_IS_NOWHERE" not in s:
    s = s.replace("#endif /* __CONFIG_H */",
                  "/* trimmed: use built-in default env only, like the proven build */\n"
                  "#define CONFIG_ENV_IS_NOWHERE\n\n#endif /* __CONFIG_H */")

if s == orig:
    print("ERROR: no changes applied", file=sys.stderr); sys.exit(1)
open(f, "w").write(s)
print("trim applied:", changed)
