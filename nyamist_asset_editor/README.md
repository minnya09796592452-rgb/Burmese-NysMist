# NYAMIST Asset Editor (MVP)

Android ARM64 asset viewer built with Godot 4.7.2 Stable.

## Current MVP scope

- Open and preview GLB / glTF 3D models.
- Orbit the model with touch or mouse drag.
- Zoom with the mouse wheel; reset the camera.
- Open PNG, JPG, JPEG, WEBP, and TGA images in a texture preview window.
- Export the currently loaded model to GLB in the app's user data folder.
- Unity asset extraction runs in GitHub Actions using UnityPy; it is not embedded in this first Android APK.

## Build

Run the GitHub Actions workflow **Build NYAMIST Asset Editor APK**. It downloads the official Godot 4.7.2 Linux editor and matching Android export templates, verifies their SHA-256 checksums, and exports an ARM64 APK.

## Unity extraction input

Place legally obtained Unity project files under repository folder `unity_input/` (or add that folder to a private fork). Run the workflow manually with **extract_unity_assets** enabled.

UnityPy extraction currently supports:
- Texture2D / Sprite -> PNG
- AudioClip -> WAV
- Mesh -> OBJ, then Blender -> GLB
- Material -> JSON property dump
- Font -> TTF / OTF
- TextAsset -> binary payload
- VideoClip -> binary payload when present

Material JSON is not a faithful conversion of Unity shader graphs into Godot materials. OBJ-to-GLB conversion does not recreate Unity skinning, animation, or complete material graphs. Those require later dedicated conversion work.

## Not included yet

- Native on-device Unity serialized asset parsing.
- FBX import/export from the Android runtime.
- Full Unity Scene / Prefab reconstruction.
- Exact Unity shader-to-Godot material conversion.
- Gameplay scripts or game logic conversion.

The app is an asset viewer/editor foundation, not a full Prisma3D replacement yet.
