# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.Estimator.ArUco do
  @moduledoc """
  Finds ArUco fiducial markers in camera frames, using OpenCV's detector
  through `evision`.

  Nest it inside a camera sensor, and it receives each frame the camera
  captures:

      sensor :camera, {BB.Camera.V4L, device: "/dev/video0", width: 640, height: 480} do
        estimator :markers, {BB.Estimator.ArUco, dictionary: :dict_4x4_50}
      end

  For every frame it publishes a `BB.Message.Vision.Fiducials` at its own path
  - `[:sensor, ..., :camera, :markers]` above - including a frame in which it
  found nothing, whose message has an empty `markers` list. The message
  carries the frame's `frame_id` and capture time.

  ## Frames

  It reads `{:raw, :I420}` frames, which every `bb_camera` driver produces.
  Detection works on greyscale, and the first `width * height` bytes of an
  I420 frame - its Y plane - are exactly that, so it detects on those bytes
  directly and converts nothing.

  A frame in any other format is ignored: nothing is published for it. A
  camera's format is fixed for its stream, so in practice that means a driver
  this estimator can't read, and nothing it publishes would ever be
  different.

  ## Pace

  Detection runs in the estimator's own process, on one of the VM's dirty CPU
  schedulers. The camera hands it the newest frame each time it finishes the
  last, so a detector slower than the camera skips frames rather than falling
  behind.

  ## Dictionaries

  A marker's ID only means something within the dictionary it was generated
  from, and a marker from another dictionary is not detected at all. Print
  markers from the dictionary you configure, with
  `Evision.ArUco.generateImageMarker/3`.
  """

  alias BB.Message
  alias BB.Message.Camera.Frame
  alias BB.Message.Vision.Fiducials
  alias BB.Message.Vision.Fiducials.Marker
  alias Evision.ArUco.ArucoDetector
  alias Evision.Constant

  @dictionaries %{
    dict_4x4_50: Constant.cv_DICT_4X4_50(),
    dict_4x4_100: Constant.cv_DICT_4X4_100(),
    dict_4x4_250: Constant.cv_DICT_4X4_250(),
    dict_4x4_1000: Constant.cv_DICT_4X4_1000(),
    dict_5x5_50: Constant.cv_DICT_5X5_50(),
    dict_5x5_100: Constant.cv_DICT_5X5_100(),
    dict_5x5_250: Constant.cv_DICT_5X5_250(),
    dict_5x5_1000: Constant.cv_DICT_5X5_1000(),
    dict_6x6_50: Constant.cv_DICT_6X6_50(),
    dict_6x6_100: Constant.cv_DICT_6X6_100(),
    dict_6x6_250: Constant.cv_DICT_6X6_250(),
    dict_6x6_1000: Constant.cv_DICT_6X6_1000(),
    dict_7x7_50: Constant.cv_DICT_7X7_50(),
    dict_7x7_100: Constant.cv_DICT_7X7_100(),
    dict_7x7_250: Constant.cv_DICT_7X7_250(),
    dict_7x7_1000: Constant.cv_DICT_7X7_1000(),
    dict_aruco_original: Constant.cv_DICT_ARUCO_ORIGINAL(),
    dict_aruco_mip_36h12: Constant.cv_DICT_ARUCO_MIP_36h12(),
    dict_apriltag_16h5: Constant.cv_DICT_APRILTAG_16h5(),
    dict_apriltag_25h9: Constant.cv_DICT_APRILTAG_25h9(),
    dict_apriltag_36h10: Constant.cv_DICT_APRILTAG_36h10(),
    dict_apriltag_36h11: Constant.cv_DICT_APRILTAG_36h11()
  }

  use BB.Estimator

  @impl BB.Estimator
  def options_schema do
    Spark.Options.new!(
      dictionary: [
        type: {:in, dictionaries()},
        default: :dict_4x4_50,
        doc: """
        The predefined dictionary markers are drawn from. `:dict_4x4_50` is
        OpenCV's `DICT_4X4_50`, and so on.
        """
      ]
    )
  end

  @doc "The dictionaries `:dictionary` accepts."
  @spec dictionaries() :: [atom()]
  def dictionaries, do: @dictionaries |> Map.keys() |> Enum.sort()

  @doc """
  The OpenCV dictionary a `:dictionary` option names, for generating markers
  the estimator will detect:

      dictionary = BB.Estimator.ArUco.dictionary(:dict_4x4_50)
      image = Evision.ArUco.generateImageMarker(dictionary, 7, 200)
  """
  @spec dictionary(atom()) :: Evision.ArUco.Dictionary.t()
  def dictionary(name) do
    @dictionaries
    |> Map.fetch!(name)
    |> Evision.ArUco.getPredefinedDictionary()
  end

  @impl BB.Estimator
  def init(opts) do
    {:ok, %{detector: detector(opts)}}
  end

  @impl BB.Estimator
  def handle_options(new_opts, state) do
    {:ok, %{state | detector: detector(new_opts)}}
  end

  @impl BB.Estimator
  def handle_input(%Message{payload: %Frame{format: {:raw, :I420}} = frame} = message, state) do
    {corners, ids, _rejected} = ArucoDetector.detectMarkers(state.detector, luma(frame))

    output =
      Message.new!(
        Fiducials,
        message.frame_id,
        [markers: markers(corners, ids), width: frame.width, height: frame.height],
        monotonic_time: message.monotonic_time,
        wall_time: message.wall_time
      )

    {:reply, [out: output], state}
  end

  def handle_input(_other, state), do: {:noreply, state}

  defp detector(opts) do
    opts
    |> Keyword.fetch!(:dictionary)
    |> dictionary()
    |> then(&ArucoDetector.arucoDetector(dictionary: &1))
  end

  defp luma(%Frame{width: width, height: height, data: data}) do
    data
    |> binary_part(0, width * height)
    |> Evision.Mat.from_binary({:u, 8}, height, width, 1)
  end

  # With nothing found, OpenCV hands back an empty `ids` matrix, which evision
  # can't represent and returns as an error tuple instead.
  defp markers([], _ids), do: []

  defp markers(corners, ids) do
    ids
    |> Evision.Mat.to_binary()
    |> ids()
    |> Enum.zip_with(corners, &%Marker{id: &1, corners: corners(&2)})
  end

  defp ids(binary), do: for(<<id::signed-native-32 <- binary>>, do: id)

  defp corners(corners) do
    for <<x::float-native-32, y::float-native-32 <- Evision.Mat.to_binary(corners)>>,
      do: {x, y}
  end
end
