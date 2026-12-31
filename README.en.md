# RX26T: two linked images, one binary — what is still missing for OTA?

[中文 README](README.md)

Two CS+ projects are linked at different addresses in Code Flash. How do we combine them into one image? Here is the less obvious question: if the image has the right size and both projects link successfully, will the MCU necessarily run the application after reset?

RX26TAADFM_OTA_3Projects is a useful experiment in **absolute link addresses, relative file offsets, and the actual MCU reset entry**. The current repository contains two identifiable firmware project directories (Boot and App), a PC-side merge script, and archived images. There is no separate third project directory, nor a complete implementation of image reception, flash updating, or jumping to App. Treat it as a firmware-layout and packaging experiment rather than a finished OTA product.

The most revealing finding: the two committed files named merged_boot_app.bin are both 96 KiB, yet **12,847 byte positions differ**, including their reset words. Let's unpack why.

## 1. Start with the files that actually participate in the build

| File | Role |
|---|---|
| [Boot.mtpj](RX26TAADFM_OTA_Boot/RX26TAADFM_OTA_Boot.mtpj) / [Boot.scfg](RX26TAADFM_OTA_Boot/RX26TAADFM_OTA_Boot.scfg) | Boot project and Smart Configurator settings |
| [App.mtpj](RX26TAADFM_OTA_App/RX26TAADFM_OTA_App.mtpj) / [App.scfg](RX26TAADFM_OTA_App/RX26TAADFM_OTA_App.scfg) | App project and peripheral settings |
| [Boot Bin link commands](RX26TAADFM_OTA_Boot/Bin/RX26TAADFM_OTA_Boot.clnk) / [App Bin link commands](RX26TAADFM_OTA_App/Bin/RX26TAADFM_OTA_App.clnk) | Assign absolute sections and export a bounded raw BIN from ABS |
| [Boot Bin MAP](RX26TAADFM_OTA_Boot/Bin/RX26TAADFM_OTA_Boot.map) / [App Bin MAP](RX26TAADFM_OTA_App/Bin/RX26TAADFM_OTA_App.map) | Actual section and symbol locations |
| [Srec_bin_RX26TAA_OTA.bat](Srec_bin_RX26TAA_OTA.bat) | Combines the two binaries using SRecord; original paths are machine-specific |
| [Root image](merged_boot_app.bin) / [same-named image under App/Bin](RX26TAADFM_OTA_App/Bin/merged_boot_app.bin) | Archived artifacts compared byte-for-byte here |
| [Boot DefaultBuild MOT](RX26TAADFM_OTA_Boot/DefaultBuild/RX26TAADFM_OTA_Boot.mot) / [App DefaultBuild MOT](RX26TAADFM_OTA_App/DefaultBuild/RX26TAADFM_OTA_App.mot) | Historical address-bearing output formats |

The R5F526TAAxFM.001 directories, App's trash, and the old root-level resetprg.c and vecttbl.c are retained as history. The actual .mtpj entries select src/smc_gen/r_bsp/mcu/all/resetprg.c and src/smc_gen/r_bsp/mcu/rx26t/vecttbl.c. Reading only the leftover startup templates can lead to a conclusion that conflicts with the MAP.

## 2. Hardware assumptions and tools: the two projects are not identical

Both .scfg files target R5F526TAAxFM. Following the package=0x8 and memory=0xA definitions in [mcu_info.h](RX26TAADFM_OTA_App/src/smc_gen/r_bsp/mcu/rx26t/mcu_info.h), [Boot BSP](RX26TAADFM_OTA_Boot/src/smc_gen/r_config/r_bsp_config.h), and [App BSP](RX26TAADFM_OTA_App/src/smc_gen/r_config/r_bsp_config.h) gives an RXv3 core in 64-pin LFQFP, 256 KiB Code Flash, 48 KiB RAM and 16 KiB Data Flash. Both set BSP_CFG_CODE_FLASH_BANK_MODE=1, explicitly Linear in the source comments, not Dual. Both also use generated BSP startup (STARTUP_DISABLE=0) and leave BOOTLOADER_PROJECT=0 rather than enabling the dedicated bootloader configuration.

| Setting | Boot | App |
|---|---:|---:|
| CS+ project version (.mtpj) | 9.14 | 9.14 |
| CC-RX (Bin MAP/build report) | V3.05.00 | V3.02.00 |
| Bundled BSP document | Rev.7.53 | Rev.7.53 |
| BSP_CFG_MCU_VCC_MV | 5000 mV | 3300 mV |
| Main oscillator | disabled; XTAL parameter 10 MHz | disabled; XTAL parameter 20 MHz |
| PLL source and factor | 16 MHz HOCO / 1 × 15 = 240 MHz | 16 MHz HOCO / 2 × 15 = 120 MHz |
| ICLK/PCLKA/PCLKC | 120 MHz | 120 MHz |
| PCLKB/PCLKD | 60 MHz | 60 MHz |
| FCLK/CFDCLK (derived from configuration macros) | 60 MHz | 30 MHz |
| User/interrupt stack | 0x1000 / 0x400 B | 0x400 / 0x200 B |
| Debug | RX E2 Lite; FINE selected in SC | RX E2 Lite; FINE selected in SC |

These are nominal calculations from configuration macros, not clock measurements. In particular, VCC, PLL and FCLK differ. Neither configuration by itself establishes the electrical requirements of a real board; verify the actual hardware, voltage/frequency ratings, reset and FINE connections independently. No board schematic, wiring photo or scope trace is present, so the LED connection and physical debugger header cannot be inferred.

See the bundled [r_bsp readme](RX26TAADFM_OTA_App/src/smc_gen/r_bsp/readme.txt) and [BSP application note](RX26TAADFM_OTA_App/src/smc_gen/r_bsp/doc/en/r01an1685ej0753-rx-bsp.pdf). Archived [Boot QualityReport](RX26TAADFM_OTA_Boot/QualityReport%28RX26TAADFM_OTA_Boot%2CBin%29.txt) and [App QualityReport](RX26TAADFM_OTA_App/QualityReport%28RX26TAADFM_OTA_App%2CBin%29.txt) show successful Bin links (zero errors/warnings) dated 2025-08-14 and 2025-10-05 respectively. No fresh compiler or hardware test was conducted for this README.

## 3. Why 0x16000 is not a programming address

![Linear Flash addresses and file-relative offsets](docs/images/flash-layout.svg)

The Bin link commands use -start to assign absolute sections, and -output=...bin=start-end to bound the address range exported to the raw file. Boot's PResetPRG starts at FFFFE000, EXCEPTVECT at FFFFFF80 and RESETVECT at FFFFFFFC. Its export is FFFFE000–FFFFFFFF with -space=FF. App begins at FFFE8000 and exports FFFE8000–FFFFDFFF, also padded with FF. Each independent link defines the fixed exception and reset vectors. Directly combining the complete address-bearing MOT files would overlap those vectors; cropping App excludes its fixed vectors and lets Boot supply the final ones.

| Inclusive address range | Size/role |
|---|---|
| 0xFFFC0000–0xFFFE7FFF | 0x28000 = 160 KiB; outside this merged BIN, not evidence of erased or allocated update space |
| 0xFFFE8000–0xFFFFDFFF | 0x16000 = 90,112 B = 88 KiB; App BIN |
| 0xFFFFE000–0xFFFFFFFF | 0x2000 = 8,192 B = 8 KiB; Boot BIN |
| 0xFFFFFF80–0xFFFFFFFB | 124 B; EXCEPTVECT |
| 0xFFFFFFFC–0xFFFFFFFF | 4 B; RESETVECT |

Assume file byte zero maps to App's start:

    Boot file offset = 0xFFFFE000 − 0xFFFE8000 = 0x16000
    Total size       = 0x16000 + 0x2000 = 0x18000 = 98,304 B
    Reset word offset = 0xFFFFFFFC − 0xFFFE8000 = 0x17FFC

That explains -offset 0x16000 in the batch file. **A raw BIN carries no base address.** If a programmer maps its first byte to 0x0 or 0xFFFC0000, even a perfectly concatenated 96 KiB image lands in the wrong place. Should authorized lab testing later require programming a dedicated recoverable board, first check the actual target, address mapping, option settings and erase range.

### Useful MAP landmarks

| Symbol/section | Boot Bin (2025-08-14) | App Bin (2025-10-05) |
|---|---:|---:|
| PResetPRG / _PowerON_Reset_PC | 0xFFFFE000, 0x56 B | 0xFFFE8000, 0x56 B |
| C$VECT (INTB table) | 0xFFFFE110–0xFFFFE50F | 0xFFFE8110–0xFFFE850F |
| _main | 0xFFFFE6AE, 1 B | 0xFFFE86AE, 0xF B |
| End of P | 0xFFFFFD5E | 0xFFFE9DAB |
| RAMDATA SECTION total | 0x1CA8 B | 0x0EAA B |
| ROMDATA SECTION total | 0x704 B | 0x704 B |
| PROGRAM SECTION total | 0x1707 B | 0x1754 B |

Boot's P end leaves 0xFFFFFF80−0xFFFFFD5F=0x221 B before the fixed vectors. It is not an unconditional estimate of available Boot space: section alignment and future linker growth matter. The two independent RAM layouts start at 0x00000004, so adding RAMDATA totals does not prove peak simultaneous RAM use. A future handoff must define who owns stacks, C data and peripheral state.

## 4. Merging a file does not implement a Boot-to-App jump

![Reset vector and startup paths](docs/images/reset-paths.svg)

The actual .mtpj-selected [Boot BSP resetprg](RX26TAADFM_OTA_Boot/src/smc_gen/r_bsp/mcu/all/resetprg.c) and [App BSP resetprg](RX26TAADFM_OTA_App/src/smc_gen/r_bsp/mcu/all/resetprg.c) set INTB and EXTB, initialize clocks, C runtime, RAM, interrupt callbacks, and register protection, configure hardware and PSW, then enter main. See the [Boot fixed vectors](RX26TAADFM_OTA_Boot/src/smc_gen/r_bsp/mcu/rx26t/vecttbl.c) and [App fixed vectors](RX26TAADFM_OTA_App/src/smc_gen/r_bsp/mcu/rx26t/vecttbl.c).

The root merged BIN ends in 00 E0 FF FF, interpreted little-endian as 0xFFFFE000. If the file is mapped correctly, the expected first reset entry is Boot, not the application at 0xFFFE8000.

However, [Boot main](RX26TAADFM_OTA_Boot/RX26TAADFM_OTA_Boot.c) has an empty body. The BSP contains a disable-interrupt/infinite-loop path after main returns. There is no implemented jump to App, integrity check, flash erase/program operation, upload protocol, power-loss recovery or bank switch.

The current [App main](RX26TAADFM_OTA_App/RX26TAADFM_OTA_App.c) assigns i_tet=100, starts TMR and enters while(1). The App Bin MAP records _u8test=0x00000604 and _i_tet=0x00000605, useful source/MAP observation points (addresses may change on rebuilding).

A future Boot-to-App handoff is more than a PC value: check the application entry against validated memory; decide who disables and clears interrupts, changes INTB/EXTB, sets stack/PSW, reinitializes C data and peripherals. App's fixed vectors are cropped from the merged image, so the current EXTB still points to the Boot table; simply relocating INTB is not enough. Both applications also contain full BSP startup and different clock/voltage settings. None of these handoff requirements has yet been implemented or validated by this example.

## 5. The application's TMR: a 100 µs match point or a 100 µs period?

[App R_Systeminit](RX26TAADFM_OTA_App/src/smc_gen/general/r_cg_hardware_setup.c) initializes clocks, PORT and TMR. [PORT configuration](RX26TAADFM_OTA_App/src/smc_gen/Config_PORT/Config_PORT.c) sets P00 low as a CMOS GPIO output; nothing proves a real LED is connected.

[TMR initialization/start](RX26TAADFM_OTA_App/src/smc_gen/Config_TMR0_TMR1/Config_TMR0_TMR1.c) cascades the TMR1 low-byte overflow into the TMR0 high byte. SC selects 16-bit mode, PCLKB/2, Compare A interrupt (vector 146, priority 15); Compare B/overflow interrupts, A/D trigger and TMO output are disabled. The [macro values](RX26TAADFM_OTA_App/src/smc_gen/Config_TMR0_TMR1/Config_TMR0_TMR1.h) are TCORA=0x0BB7 (2999) and TCORB=0x003B (59).

    Counter clock = 60 MHz / 2 = 30 MHz
    SC input A = 100 µs → 100 µs × 30 MHz − 1 = 2999
    SC input B =   2 µs →   2 µs × 30 MHz − 1 = 59

Here is the important detail: generated code selects _00_TMR_CNT_CLR_DISABLE, so Compare A does not automatically clear the counter. The [CMIA0 ISR](RX26TAADFM_OTA_App/src/smc_gen/Config_TMR0_TMR1/Config_TMR0_TMR1_user.c) user body is also empty. The 100 µs is the configured compare point, not an established 100 µs cyclic task. Under uninterrupted 16-bit free-running counting at 30 MHz, consecutive matches at the same count are theoretically 65536/30MHz≈2.18453 ms apart. The first match depends on initial count and hardware timing rules. No waveform is recorded; this is not demonstrated 10 kHz interrupt behavior or LED blinking.

## 6. Why the two similarly named BINs are not interchangeable

![Byte-level checks on historical images](docs/images/artifact-check.svg)

We decoded record type, address, length and checksum of the committed S-record/Intel HEX files, and compared raw binary bytes offline. No board operation or new CS+ build was performed.

| Committed artifact | Offline result |
|---|---|
| App/Bin/RX26TAADFM_OTA_App.bin | 90,112 B |
| Boot/Bin/RX26TAADFM_OTA_Boot.bin | 8,192 B; reset word 0xFFFFE000 |
| Root merged_boot_app.bin | 98,304 B; exactly the concatenation of those two BINs |
| App/Bin/merged_boot_app.bin | Also 98,304 B but differs at 12,847 offset positions (6,009 App; 6,838 Boot); reset word 0xFFFC0000 outside this file mapped at 0xFFFE8000 |
| Boot DefaultBuild [full MOT](RX26TAADFM_OTA_Boot/DefaultBuild/RX26TAADFM_OTA_Boot.mot) | All 491 S-record checksums valid; 7,691 addressed bytes: 0xFFFC0000–0xFFFC1D5E, 44 option-setting bytes, 128 top vector bytes; reset 0xFFFC0000 |
| Boot DefaultBuild [cropped _boot.mot](RX26TAADFM_OTA_Boot/DefaultBuild/RX26TAADFM_OTA_Boot_boot.mot) | All 11 records valid; only 128 data bytes at 0xFFFFFF80–0xFFFFFFFF, no code at 0xFFFFE000; reset still 0xFFFC0000 |
| Boot [Hex mode HEX](RX26TAADFM_OTA_Boot/Hex/RX26TAADFM_OTA_Boot.hex) | All 5 Intel HEX records valid; only the top 128 bytes; entry 0xFFFC0000 |
| App DefaultBuild MOT and [same-named Bin MOT](RX26TAADFM_OTA_App/Bin/RX26TAADFM_OTA_App.mot) | Exactly the same file; all 491 S-records valid; 7,697 addressed bytes (program 0xFFFE8000–0xFFFE9D64, 44 option-setting bytes and 128 top vector bytes), reset 0xFFFE8000 |
| App DefaultBuild [HEX](RX26TAADFM_OTA_App/DefaultBuild/RX26TAADFM_OTA_App.hex) | All 48 Intel HEX checksums valid; 7,697 addressed bytes, same ranges as the old MOT |

The old App MOT spans 7,525 bytes within today's App BIN range: 1,585 match, 5,940 differ. The [App DefaultBuild MAP](RX26TAADFM_OTA_App/DefaultBuild/RX26TAADFM_OTA_App.map) has a 1-byte main and P end 0xFFFE9D64, while the Bin MAP has a 0xF-byte main and TMR drivers. These are not the same build. Likewise the [Boot DefaultBuild MAP](RX26TAADFM_OTA_Boot/DefaultBuild/RX26TAADFM_OTA_Boot.map) links the program at 0xFFFC0000. Cropping its vectors does not relocate the code to 0xFFFFE000.

### Reproduce the offline comparison without CS+ or a programmer

Run Python 3 from the repository root (read-only file operations):

    from pathlib import Path
    def read(p): return Path(p).read_bytes()
    app = read("RX26TAADFM_OTA_App/Bin/RX26TAADFM_OTA_App.bin")
    boot = read("RX26TAADFM_OTA_Boot/Bin/RX26TAADFM_OTA_Boot.bin")
    root = read("merged_boot_app.bin")
    other = read("RX26TAADFM_OTA_App/Bin/merged_boot_app.bin")
    assert len(app) == 0x16000 and len(boot) == 0x2000
    assert len(root) == len(other) == 0x18000
    assert root == app + boot
    for label, raw in [("root", root), ("nested", other)]:
        entry = int.from_bytes(raw[-4:], "little")
        print(label, len(raw), f"reset=0x{entry:08X}",
              "entry covered:", 0xFFFE8000 <= entry <= 0xFFFFFFFF)
    print("mismatching offsets:", sum(a != b for a,b in zip(root,other)))

Expected for the committed artifacts:

    root 98304 reset=0xFFFFE000 entry covered: True
    nested 98304 reset=0xFFFC0000 entry covered: False
    mismatching offsets: 12847

The covered check is only an address-range test, not validation of executable instructions, authentication, or successful board startup.

## 7. Rebuild the intended image instead of mixing build modes

1. Open the two .mtpj projects and confirm the actual MCU, compiler, and board configuration. Keep the archived artifacts backed up.
2. Select **Bin** in each project. On rebuilding, inspect PResetPRG, fixed-vector locations, export ranges and FF padding in the MAP/commands rather than relying only on Build ended.
3. The [batch file](Srec_bin_RX26TAA_OTA.bat) has hard-coded local paths. Check your SRecord installation and paths in a local copy and use a new output filename. The essential command, from repository root, is:

    srec_cat "RX26TAADFM_OTA_App/Bin/RX26TAADFM_OTA_App.bin" -Binary -offset 0x0 "RX26TAADFM_OTA_Boot/Bin/RX26TAADFM_OTA_Boot.bin" -Binary -offset 0x16000 -o merged_check.bin -Binary

4. Verify size, concatenation, MAP addresses and reset word of the new output. The historical [merge_boot_main.txt](RX26TAADFM_OTA_App/merge_boot_main.txt) names its output merged_boot_main.bin, not either committed merged_boot_app.bin.
5. The [Boot sub_bin.txt](RX26TAADFM_OTA_Boot/sub_bin.txt) and [App sub_bin.txt](RX26TAADFM_OTA_App/sub_bin.txt) show historical ABS conversion and merge experiments (STYP/IHEX/Binary). The latter requests the full 0xFFFC0000–0xFFFFFFFF 256 KiB span, not the current 96 KiB export.

One more distinction: the BSP has separately addressed option-setting ranges at 0x00120040/48/50/A0. The older MOT/HEX contains these bytes but the upper-address raw BIN does not. For production programming of startup mode or protection options, check the device manual, authorized programming process and readback rather than blindly applying historical defaults to hardware.

## 8. What would count as OTA completion?

| Requirement | Present evidence | Still needed |
|---|---|---|
| Link and package | MAP/BIN artifacts, byte-level concatenation check | Rebuild in explicitly controlled configurations; independently verify all outputs |
| Boot reset entry | root image points inside Boot | If authorized hardware testing is needed, observe reset PC, flash readback and startup on a recoverable test board |
| App execution | current TMR source and App Bin MAP | define Boot-to-App transition and exception/interrupt ownership; actual App entry, variables and IRQ observation |
| OTA protocol / Flash update | unimplemented | transport, address validation, integrity check, erase/write, error handling, reliable signature/version and failure policy |
| Power-loss recovery / dual bank | current BSP Linear; no board record | establish actual Flash mapping, then implement and verify power-loss recovery/rollback |

This documentation change adds bilingual explanations and original SVG diagrams only. Firmware, configuration, historical records and artifacts are unchanged. Existing Renesas copyright and BSD-3-Clause notices in generated source are retained. The figures are redrawn from linker maps, code and artifact bytes; they are not board schematics or measurement screenshots.
