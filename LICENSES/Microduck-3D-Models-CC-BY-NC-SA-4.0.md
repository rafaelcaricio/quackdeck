# Pollen Robotics Microduck 3D Models — CC BY-NC-SA 4.0

QuackDeck bundles `MicroduckReal.scn` (`ios/QuackDeck/Resources/MicroduckReal.scn`), an adapted SceneKit 3D assembly built from Pollen Robotics' Open Microduck CAD/STL meshes and kinematic assembly (`robot_walk.xml`).

## Upstream Attribution

- **Original work:** Microduck 3D CAD / STL model files (`src/mjlab_microduck/robot/microduck/assets/*.stl`)
- **Author / Copyright:** Copyright Pollen Robotics
- **Upstream repository:** https://github.com/pollen-robotics/microduck_rl
- **License:** Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0)
- **License URL:** https://creativecommons.org/licenses/by-nc-sa/4.0/

## Summary of Adaptations in QuackDeck

The bundled `MicroduckReal.scn` file was generated from upstream binary `.stl` meshes and `robot_walk.xml` via `scripts/build-microduck-scn.swift` with the following changes:

1. Converted binary STL triangles into creased SceneKit geometry (`36°` normal crease angle, vertex welding) in `+Y` up standing default pose (`DEFAULT_POSITION`).
2. Named the 15 `xl330` servo nodes `servo_10`..`servo_34` so QuackDeck's Vet Book 3D X-Ray view can inspect and color individual servos using live/recorded telemetry.
3. Categorized outer shell parts (`shell_*`) and internal hardware (`inner_*`) for translucent X-Ray rendering.

## CC BY-NC-SA 4.0 Terms

You are free to:
- **Share** — copy and redistribute the material in any medium or format.
- **Adapt** — remix, transform, and build upon the material.

Under the following terms:
- **Attribution** — You must give appropriate credit, provide a link to the license, and indicate if changes were made.
- **NonCommercial** — You may not use the material for commercial purposes.
- **ShareAlike** — If you remix, transform, or build upon the material, you must distribute your contributions under the same license as the original (`CC BY-NC-SA 4.0`, https://creativecommons.org/licenses/by-nc-sa/4.0/).

Note: QuackDeck's source code and Pollen Robotics' Rust protocol crates (`duck-auth`, `duck-ble`, `duck-ipc-proto` from `pollen-robotics/microduck`) remain licensed under the Apache License, Version 2.0 (`LICENSE`). Only `MicroduckReal.scn` and its upstream `.stl` geometry are governed by CC BY-NC-SA 4.0.
