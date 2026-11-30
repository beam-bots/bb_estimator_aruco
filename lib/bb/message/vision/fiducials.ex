# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.Message.Vision.Fiducials do
  @moduledoc """
  The fiducial markers found in one camera frame.

  A reading, like `BB.Message.Sensor.LaserScan`: one message per frame
  examined, whether or not anything was found in it. An empty `markers` list
  says the detector looked and saw nothing, which a consumer tracking a marker
  needs to know as much as it needs a sighting.

  The envelope is the frame's: `frame_id` is the camera that captured it, and
  `monotonic_time` and `wall_time` are when it was captured rather than when
  detection finished, so an estimator downstream measures age from when the
  scene was seen.

  ## Fields

  - `markers` - one `BB.Message.Vision.Fiducials.Marker` per marker found
  - `width`, `height` - the dimensions of the frame the markers were found in,
    in pixels, so that corners can be read without the frame itself

  ## Corners

  Each corner is an `{x, y}` tuple of floats in pixel coordinates: `x`
  rightwards and `y` downwards from the top-left of the frame, with whole
  numbers at pixel centres, as OpenCV reports them. The four of a marker are
  in the marker's own order - top-left, top-right, bottom-right, bottom-left
  as the marker is printed - however it is rotated in the frame.

  Every corner lies within the frame: from `-0.5` to `width - 0.5`
  horizontally and `-0.5` to `height - 0.5` vertically, the frame's extent
  when whole numbers are pixel centres. `c:BB.Message.validate/1` refuses a
  message whose corners don't, with
  `BB.Error.Invalid.Vision.CornerOutsideFrame`.

  The same marker ID can appear more than once in a frame, if it was printed
  more than once.

  ## Examples

      alias BB.Message.Vision.Fiducials
      alias BB.Message.Vision.Fiducials.Marker

      {:ok, msg} =
        Fiducials.new(:camera,
          width: 640,
          height: 480,
          markers: [
            %Marker{
              id: 7,
              corners: [{100.0, 50.0}, {159.0, 50.0}, {159.0, 109.0}, {100.0, 109.0}]
            }
          ]
        )
  """

  alias BB.Error.Invalid.Vision.CornerOutsideFrame
  alias BB.Message.Vision.Fiducials.Marker

  defstruct [:markers, :width, :height]

  use BB.Message,
    schema: [
      markers: [
        type: {:custom, __MODULE__, :validate_markers, []},
        required: true,
        doc: "The markers found, as `BB.Message.Vision.Fiducials.Marker` structs"
      ],
      width: [type: :pos_integer, required: true, doc: "Frame width in pixels"],
      height: [type: :pos_integer, required: true, doc: "Frame height in pixels"]
    ]

  @type t :: %__MODULE__{
          markers: [Marker.t()],
          width: pos_integer(),
          height: pos_integer()
        }

  @impl BB.Message
  def validate(%__MODULE__{} = fiducials) do
    outside =
      for marker <- fiducials.markers,
          corner <- marker.corners,
          not inside?(corner, fiducials),
          do: {marker, corner}

    case outside do
      [] ->
        :ok

      [{marker, corner} | _] ->
        {:error,
         CornerOutsideFrame.exception(
           id: marker.id,
           corner: corner,
           width: fiducials.width,
           height: fiducials.height
         )}
    end
  end

  @doc false
  @spec validate_markers(term()) :: {:ok, [Marker.t()]} | {:error, String.t()}
  def validate_markers(markers) when is_list(markers) do
    case Enum.find_index(markers, &(not Marker.valid?(&1))) do
      nil ->
        {:ok, markers}

      index ->
        {:error,
         "expected element #{index} to be a marker with a non-negative integer id and " <>
           "four {x, y} float corners, got: #{inspect(Enum.at(markers, index))}"}
    end
  end

  def validate_markers(markers), do: {:error, "expected a list, got: #{inspect(markers)}"}

  defp inside?({x, y}, %{width: width, height: height}),
    do: x >= -0.5 and x <= width - 0.5 and y >= -0.5 and y <= height - 0.5

  defimpl BB.Camera.Annotation do
    @moduledoc """
    Draws each marker over the frame it was found in: its outline, its ID
    from its centre, and a dot on its first corner - the printed marker's top-left -
    so which way up it is can be seen.

    The layer lives for 250 milliseconds after capture. The detector publishes
    once per frame, including frames with nothing in them, so a newer result
    normally replaces this one within a frame interval; 250ms is two and a half
    of those at 10fps and seven at 30fps. That rides out a dropped frame or a
    slow detection without leaving a stalled detector's last sighting over live
    video for long.
    """

    import BB.Unit

    alias BB.Camera.Annotation.{Circle, Layer, Points, Text}

    @lifetime ~u(250 millisecond)

    @outline %{red: 0.0, green: 1.0, blue: 0.0, alpha: 1.0}
    @first_corner %{red: 1.0, green: 0.0, blue: 0.0, alpha: 1.0}
    @label %{red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0}
    @label_background %{red: 0.0, green: 0.0, blue: 0.0, alpha: 0.6}

    def layer(fiducials) do
      Layer.new!(
        width: fiducials.width,
        height: fiducials.height,
        lifetime: @lifetime,
        primitives: Enum.flat_map(fiducials.markers, &draw_marker/1)
      )
    end

    # Fiducials put whole numbers at pixel centres, as OpenCV does; an
    # annotation's origin is the top-left corner of the top-left pixel.
    defp draw_marker(marker) do
      [first | _] = corners = Enum.map(marker.corners, fn {x, y} -> {x + 0.5, y + 0.5} end)
      side = side_length(corners)

      [
        Points.new!(type: :line_loop, points: corners, outline_color: @outline, thickness: 2.0),
        Circle.new!(position: first, diameter: max(side / 6, 4.0), fill_color: @first_corner),
        Text.new!(
          position: centre(corners),
          text: Integer.to_string(marker.id),
          font_size: max(side / 3, 10.0),
          text_color: @label,
          background_color: @label_background
        )
      ]
    end

    defp centre(corners) do
      {xs, ys} = Enum.unzip(corners)
      {Enum.sum(xs) / 4, Enum.sum(ys) / 4}
    end

    defp side_length(corners) do
      corners
      |> Enum.zip(tl(corners) ++ [hd(corners)])
      |> Enum.map(fn {{x1, y1}, {x2, y2}} -> :math.sqrt((x2 - x1) ** 2 + (y2 - y1) ** 2) end)
      |> Enum.sum()
      |> Kernel./(4)
    end
  end
end
