<!--
SPDX-FileCopyrightText: 2026 James Harton

SPDX-License-Identifier: Apache-2.0
-->

# AGENTS.md

Guidance for coding assistants working on `bb_estimator_aruco`.

## What this package is

An ArUco fiducial marker detector for Beam Bots. It owns `BB.Estimator.ArUco`,
a `BB.Estimator` that nests inside a `bb_camera` camera sensor, and
`BB.Message.Vision.Fiducials`, the payload it publishes. Detection is
OpenCV's, through `evision`, which is a hard dependency: this package *is*
the evision detector.

It does not estimate a marker's pose. That needs camera intrinsics and the
marker's physical size, and neither exists anywhere in the ecosystem yet.

## Design decisions worth not re-litigating

- **It detects on the Y plane and converts nothing.** The first
  `width * height` bytes of an I420 frame are the luma plane, which is the
  greyscale image the detector wants. `binary_part/3` takes them as a
  sub-binary, and `Evision.Mat.from_binary/5` reads them as a `height x width`
  single-channel matrix. No colour conversion happens, in Elixir or in
  OpenCV.
- **A non-I420 frame is ignored, not refused.** That follows every other
  estimator here (`bb_estimator_ahrs` ignores a non-`Imu` input). Refusing -
  `{:stop, ...}` - would crash-loop the estimator against a camera whose
  format is fixed for its stream, and every `bb_camera` driver produces I420
  anyway. NV12 and the other Y-first planar formats would be a one-clause
  change if a driver ever produces them.
- **One message per frame, including empty ones.** "I looked and saw
  nothing" is information a tracker needs; silence can't be told apart from
  a stalled camera.
- **The output envelope is the frame's.** `frame_id`, `monotonic_time` and
  `wall_time` are copied from the frame, so downstream `max_input_age` and
  latency measure from capture, not from when detection finished.
- **The detector is built in `init/1` and rebuilt in `handle_options/2`.**
  Never per frame. Rebuilding on option change is what makes a
  `param/1`-backed `dictionary` actually take effect.
- **The payload is `BB.Message.Vision.Fiducials`, not ArUco-specific.**
  An AprilTag detector would publish the same shape. It is a naked-noun
  reading (`bb/AGENTS.md`'s convention), like `LaserScan`. "Fiducials" rather
  than "Markers" because "marker" in robotics tooling usually means an RViz
  visualisation marker. If a second detector package appears, the payload
  belongs in `bb` or a shared package rather than being copied.
- **Corners are `{x, y}` float tuples.** `bb` has no 2D point type, and its
  small geometric types (`BB.Math.Vec3`, `BB.Math.Transform2D`) are
  deliberately plain floats rather than `Nx` tensors. A `Vec3` with `z = 0`
  would claim metres; these are pixels.
- **Per-marker shape is checked by the schema, frame bounds by
  `c:BB.Message.validate/1`.** Four float corners and a non-negative integer
  ID concern one field, so they live in the schema's custom type. Corners
  must lie within `-0.5..width - 0.5` by `-0.5..height - 0.5`, the frame's
  extent with whole numbers at pixel centres; that needs `width` and
  `height`, so it is the cross-field check. A detector can't see outside its
  frame, so a corner there means coordinates and dimensions disagree.
- **`Fiducials` implements `BB.Camera.Annotation`**, so a viewer draws each
  marker's outline, ID and first corner over the video without knowing the
  payload. The lifetime is fixed at 250ms because the protocol sees only the
  payload: a few frame intervals at common rates, since a result arrives with
  every frame. Corners move by half a pixel on the way, from OpenCV's
  pixel-centre origin to the annotation's pixel-corner one.
- **No corner refinement.** OpenCV's default (`cornerRefinementMethod`
  none) puts corners on whole pixels, which the tests and the iex workflow
  are happy with. Sub-pixel refinement matters once markers become poses;
  add it as an option then, with a reason.

## Tests are event-driven, never timed

The robot tests nest the estimator in `BB.Camera.Synthetic` with
`clock: :external` and computed frames (`test/support/marker_frames.ex`
draws markers from `Evision.ArUco.generateImageMarker/3` onto a white
canvas). Each test captures a frame, then `assert_receive`s the published
`Fiducials`. Collect each output before capturing the next frame - the
camera holds only the latest, so capturing several first asserts on
scheduling.

No `Process.sleep/1` and no timed `refute_receive`, per the workspace rules.

## Running things

```bash
mix check --no-retry     # the quality gate
mix test
```

In the workspace, run with `BB_VERSION=local` to resolve `bb` and
`bb_camera` from the sibling checkouts.

## Licensing headers

Every source file carries an SPDX header - `#` for code, an HTML comment for
Markdown, a `<file>.license` sidecar for anything else. `mix check` runs
`reuse lint`. A new file credits the user you're working for, from
`git config user.name`, with the current year.
