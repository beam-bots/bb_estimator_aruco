<!--
SPDX-FileCopyrightText: 2026 James Harton

SPDX-License-Identifier: Apache-2.0
-->

# BB.Estimator.ArUco Usage Rules

`bb_estimator_aruco` provides `BB.Estimator.ArUco`, an estimator that finds
ArUco fiducial markers in [Beam Bots](https://hexdocs.pm/bb) camera frames
using OpenCV through `evision`, and the `BB.Message.Vision.Fiducials` payload
it publishes. For framework basics see `bb`'s rules; for cameras see
`bb_camera`'s. This file covers only what is specific to this package.

## Core principles

1. **It nests inside a camera sensor, and nowhere else.** Frames reach it
   through the camera's `BB.Estimator.Source`, not through `BB.PubSub` - a
   camera never publishes frames. Declared under a `link`, it receives
   nothing.
2. **It publishes once per frame it examines, found or not.** An empty
   `markers` list means "looked, saw nothing". Don't treat the absence of a
   message as the absence of markers; treat an empty list that way.
3. **The output carries the frame's capture time.** `monotonic_time` and
   `wall_time` are when the frame was captured, not when detection finished,
   so `max_input_age` and latency downstream are measured from when the scene
   was seen.
4. **It skips frames rather than queueing them.** It is handed the newest
   frame each time it finishes the last. Consecutive messages are not
   consecutive frames; use the timestamps, not a count.
5. **Only `{:raw, :I420}` frames are read.** Every `bb_camera` driver produces
   them. A frame in any other format is ignored and nothing is published.

## Wiring it in

```elixir
topology do
  link :head do
    sensor :camera, {BB.Camera.V4L, device: "/dev/video0", width: 640, height: 480} do
      estimator :markers, {BB.Estimator.ArUco, dictionary: :dict_4x4_50}
    end
  end
end
```

Subscribe at the estimator's path:

```elixir
BB.subscribe(MyRobot, [:sensor, :head, :camera, :markers])

receive do
  {:bb, _path, %BB.Message{payload: %BB.Message.Vision.Fiducials{} = fiducials}} ->
    for marker <- fiducials.markers, do: {marker.id, marker.corners}
end
```

## Options

| Option | Default | |
|---|---|---|
| `dictionary` | `:dict_4x4_50` | The predefined dictionary. `BB.Estimator.ArUco.dictionaries/0` lists them: `:dict_4x4_50` through `:dict_7x7_1000`, `:dict_aruco_original`, `:dict_aruco_mip_36h12`, and the `:dict_apriltag_*` families. |

`dictionary` may be a `param/1` reference; changing it rebuilds the detector.

## Generating markers

```bash
mix bb_estimator_aruco.gen.markers -d dict_4x4_50 --ids 0..3,7 -o markers --sheet
```

Each marker goes to `<dictionary>_<id>.png`; `--sheet` adds
`<dictionary>_sheet.png` with all of them tiled. `--size` sets the marker's
side in pixels (default 400) and `--border` the white border (default one
cell). IDs beyond the dictionary's size are refused. It needs only evision:
it starts no application and no robot.

## The payload

`BB.Message.Vision.Fiducials`:

- `markers` - a list of `BB.Message.Vision.Fiducials.Marker`, each with an
  integer `id` and four `corners`;
- `width`, `height` - the frame's size in pixels.

Corners are `{x, y}` float tuples in pixels, `x` right and `y` down from the
frame's top-left, in the marker's own order: top-left, top-right,
bottom-right, bottom-left *as printed*, however the marker is rotated in the
frame. The corner order is how to tell a marker's orientation.

`Fiducials` implements `BB.Camera.Annotation`, so a viewer such as
`bb_liveview` draws each marker over the camera's video as an outline, a dot
on its first corner and its ID. The layer lasts 250 ms after the frame it came
from, so it clears by itself if the estimator stops.

## Anti-patterns

- **Printing markers from a different dictionary.** They are not detected at
  all - not misread, just absent. Generate them with
  `mix bb_estimator_aruco.gen.markers --dictionary <the estimator's dictionary>`.
- **Printing markers without a white border.** The detector needs a quiet
  zone around the black outline; a marker printed edge-to-edge on dark
  material is rarely found. The Mix task adds one cell's width by default;
  don't trim it off.
- **Reading an ID without its dictionary.** ID 7 in `:dict_4x4_50` and ID 7
  in `:dict_6x6_250` are unrelated markers, and the payload doesn't say which
  dictionary it came from.
- **Expecting one message per captured frame.** A detector slower than the
  camera skips frames by design.
- **Treating corners as metres.** They are pixels in the image. Turning them
  into a pose needs the camera's intrinsics and the marker's physical size,
  which this package does not have.

## Further reading

- `BB.Estimator.ArUco` and `BB.Message.Vision.Fiducials` on hexdocs.
- `BB.Estimator` in `bb`, and `BB.Camera.EstimatorSource` in `bb_camera`.
