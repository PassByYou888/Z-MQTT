# Z-MQTT source data

This directory keeps the original inputs actually used when Z-MQTT was packaged for open source, for auditing and reproducibility.

## CodeBuilder source

`codebuilder/Z-MQTT.code_cfg` is the export configuration used by `SourceCodeBuilderTool` in this run (an unmodified copy; SHA-256 `F3C9559E676EA9BE9F4AE8C1A36FB97C2181AAC713F60BFC237556D7C983FF4A`). It contains 7 rules:

- export `*.pas` from `<core-lib>\mqtt` into `src\` (10 `Z.MQTT.*` units);
- export the Z base dependency closure from the top level of `<core-lib>` by explicit file name into `dep\` (33 `.pas`, 47 `.inc`, 2 `.obj` plus the cleaned `Z.Define.inc`, 83 files in total); the list includes `Z.Delphi.JsonDataObjects.pas`, required by `Z.Json.pas` on the Delphi branch;
- export `<core-lib>\mqtt\Z.MQTT.md` into `docs\`, `<core-lib>\mqtt\kb\*.md` into `docs\kb\` and `<core-lib>\mqtt\doc\*.md` into `docs\doc\`;
- collect the Delphi GUI demos from `<demos>\MQTT_Demo` into `demos\delphi\` and the Lazarus GUI demos from `<demos>\MQTT_Demo` into `demos\lazarus\` (recursive scan, excluding binaries, logs, compiler intermediates and directories such as `Binary`, `tools`, `Temp`, `build`);
- output directory `<repos>\Z-MQTT`, rewrite filters including `*.pas`, `*.dpr`, `*.dpk`, `*.pp`, `*.lpr`, `*.inc`, and an added `Z.Define.inc` include at the top of each unit.

The drive letters and absolute paths in this file (`<core-lib>\mqtt`, `<core-lib>`, `<demos>\MQTT_Demo`, `<demos>\MQTT_Demo`, `<repos>\Z-MQTT`) are the real build environment; adjust the source directories and `Output_Path` for another machine when reproducing the export.

Measured result of this run: selected 361, copied 55, patched 1, include added 1, verified 122, errors 0, `RESULT SUCCESS`. After the first export pass the Delphi branch failed to compile with F2613 (missing `Z.Delphi.JsonDataObjects.pas`), so step 1 was rolled back, that file was added to the `Rule_2` list and the export was re-run; `dep\` ended up with 83 files.

## Tools not used in this run

- **No PascalUnitRewriter source**: the repository keeps the original `Z.MQTT.*` unit and file names unchanged (confirmed by the user); no namespace rewrite was performed, so there is no `job.json` or `.OX2` rewrite job file.
- **Other packaging inputs**: `demos/pmmake.pms` (project generation script), `demos/screenshots/` (108 JPG screenshots converted from the original PNG captures with the MemoryRaster library at quality 50; the original PNGs were deleted afterwards) and `.gitignore` were written or generated directly in the repository and are not part of the CodeBuilder configuration.