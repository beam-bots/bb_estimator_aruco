# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.Estimator.ArUcoTest do
  use ExUnit.Case, async: false

  alias BB.Camera
  alias BB.Camera.Synthetic
  alias BB.Estimator.ArUco
  alias BB.Estimator.ArUco.MarkerFrames
  alias BB.Message
  alias BB.Message.Camera.Frame
  alias BB.Message.Vision.Fiducials
  alias BB.Message.Vision.Fiducials.Marker

  @output_path [:sensor, :base, :camera, :markers]

  @single {:dict_4x4_50, 7, 60, {100, 50}}
  @several [
    {:dict_4x4_50, 3, 50, {20, 20}},
    {:dict_4x4_50, 21, 50, {130, 20}},
    {:dict_4x4_50, 42, 50, {240, 120}}
  ]
  @other_dictionary {:dict_6x6_250, 7, 60, {100, 50}}

  defmodule SingleMarker do
    @moduledoc false
    use BB

    topology do
      link :base do
        sensor :camera,
               {Synthetic,
                clock: :external,
                width: MarkerFrames.width(),
                height: MarkerFrames.height(),
                frames: [MarkerFrames.frame([{:dict_4x4_50, 7, 60, {100, 50}}])]} do
          estimator(:markers, ArUco)
        end
      end
    end
  end

  defmodule SeveralMarkers do
    @moduledoc false
    use BB

    topology do
      link :base do
        sensor :camera,
               {Synthetic,
                clock: :external,
                width: MarkerFrames.width(),
                height: MarkerFrames.height(),
                frames: [
                  MarkerFrames.frame([
                    {:dict_4x4_50, 3, 50, {20, 20}},
                    {:dict_4x4_50, 21, 50, {130, 20}},
                    {:dict_4x4_50, 42, 50, {240, 120}}
                  ])
                ]} do
          estimator(:markers, ArUco)
        end
      end
    end
  end

  defmodule NoMarkers do
    @moduledoc false
    use BB

    topology do
      link :base do
        sensor :camera,
               {Synthetic,
                clock: :external,
                width: MarkerFrames.width(),
                height: MarkerFrames.height(),
                frames: [MarkerFrames.frame([])]} do
          estimator(:markers, ArUco)
        end
      end
    end
  end

  defmodule OtherDictionary do
    @moduledoc false
    use BB

    topology do
      link :base do
        sensor :camera,
               {Synthetic,
                clock: :external,
                width: MarkerFrames.width(),
                height: MarkerFrames.height(),
                frames: [MarkerFrames.frame([{:dict_6x6_250, 7, 60, {100, 50}}])]} do
          estimator(:markers, ArUco)
        end
      end
    end
  end

  defmodule MatchingDictionary do
    @moduledoc false
    use BB

    topology do
      link :base do
        sensor :camera,
               {Synthetic,
                clock: :external,
                width: MarkerFrames.width(),
                height: MarkerFrames.height(),
                frames: [MarkerFrames.frame([{:dict_6x6_250, 7, 60, {100, 50}}])]} do
          estimator(:markers, {ArUco, dictionary: :dict_6x6_250})
        end
      end
    end
  end

  describe "detecting markers in camera frames" do
    test "a single marker's ID and corners" do
      start_robot(SingleMarker)

      :ok = Synthetic.capture_frame(SingleMarker, :camera)

      assert_receive {:bb, @output_path, %Message{payload: %Fiducials{} = fiducials}}
      assert %Fiducials{width: 320, height: 240, markers: [%Marker{id: 7} = marker]} = fiducials
      assert_corners_near(marker.corners, MarkerFrames.expected_corners(@single))
    end

    test "several markers" do
      start_robot(SeveralMarkers)

      :ok = Synthetic.capture_frame(SeveralMarkers, :camera)

      assert_receive {:bb, @output_path, %Message{payload: %Fiducials{markers: markers}}}
      found = markers |> Enum.sort_by(& &1.id)
      assert Enum.map(found, & &1.id) == [3, 21, 42]

      for {marker, placement} <- Enum.zip(found, @several) do
        assert_corners_near(marker.corners, MarkerFrames.expected_corners(placement))
      end
    end

    test "a frame with no markers still publishes, with an empty list" do
      start_robot(NoMarkers)

      :ok = Synthetic.capture_frame(NoMarkers, :camera)

      assert_receive {:bb, @output_path, %Message{payload: %Fiducials{markers: []}}}
    end

    test "a marker from another dictionary is not detected" do
      start_robot(OtherDictionary)

      :ok = Synthetic.capture_frame(OtherDictionary, :camera)

      assert_receive {:bb, @output_path, %Message{payload: %Fiducials{markers: []}}}
    end

    test "the same marker is detected with its own dictionary" do
      start_robot(MatchingDictionary)

      :ok = Synthetic.capture_frame(MatchingDictionary, :camera)

      assert_receive {:bb, @output_path, %Message{payload: %Fiducials{markers: [marker]}}}
      assert marker.id == 7
      assert_corners_near(marker.corners, MarkerFrames.expected_corners(@other_dictionary))
    end

    test "every frame is answered, not only the first" do
      start_robot(SingleMarker)

      for _ <- 1..3 do
        :ok = Synthetic.capture_frame(SingleMarker, :camera)
        assert_receive {:bb, @output_path, %Message{payload: %Fiducials{markers: [_]}}}
      end
    end
  end

  describe "the output envelope" do
    test "carries the frame's capture time and frame_id" do
      start_robot(SingleMarker)
      {:ok, subscription} = Camera.subscribe(SingleMarker, :camera)
      ref = subscription.ref
      :ok = Camera.request(subscription)

      :ok = Synthetic.capture_frame(SingleMarker, :camera)

      assert_receive {:bb_camera, ^ref, %Message{payload: %Frame{}} = frame}
      assert_receive {:bb, @output_path, %Message{payload: %Fiducials{}} = output}

      assert output.frame_id == :camera
      assert output.frame_id == frame.frame_id
      assert output.monotonic_time == frame.monotonic_time
      assert output.wall_time == frame.wall_time
    end
  end

  describe "handle_input/2" do
    test "ignores a frame that isn't I420" do
      {:ok, state} = ArUco.init(dictionary: :dict_4x4_50)

      frame =
        Message.new!(Frame, :camera,
          format: {:raw, :RGB},
          width: 4,
          height: 2,
          data: :binary.copy(<<255>>, 4 * 2 * 3)
        )

      assert {:noreply, ^state} = ArUco.handle_input(frame, state)
    end

    test "detects with the dictionary handle_options/2 changed it to" do
      {:ok, state} = ArUco.init(dictionary: :dict_4x4_50)
      frame = i420_message(MarkerFrames.frame([@other_dictionary]))

      assert {:reply, [out: %Message{payload: %Fiducials{markers: []}}], state} =
               ArUco.handle_input(frame, state)

      {:ok, state} = ArUco.handle_options([dictionary: :dict_6x6_250], state)

      assert {:reply, [out: %Message{payload: %Fiducials{markers: [%Marker{id: 7}]}}], _state} =
               ArUco.handle_input(frame, state)
    end
  end

  describe "options" do
    test "dictionary defaults to :dict_4x4_50" do
      assert {:ok, opts} = Spark.Options.validate([], ArUco.options_schema())
      assert opts[:dictionary] == :dict_4x4_50
    end

    test "an unknown dictionary is refused" do
      assert {:error, _} =
               Spark.Options.validate([dictionary: :dict_9x9_1], ArUco.options_schema())
    end

    test "every dictionary offered can be built" do
      for name <- ArUco.dictionaries() do
        assert %Evision.ArUco.Dictionary{} = ArUco.dictionary(name)
      end
    end
  end

  defp i420_message(data) do
    Message.new!(Frame, :camera,
      format: {:raw, :I420},
      width: MarkerFrames.width(),
      height: MarkerFrames.height(),
      data: data
    )
  end

  defp assert_corners_near(actual, expected) do
    assert length(actual) == length(expected)

    for {{ax, ay}, {ex, ey}} <- Enum.zip(actual, expected) do
      assert abs(ax - ex) <= 1.0 and abs(ay - ey) <= 1.0,
             "expected corner near #{inspect({ex, ey})}, got #{inspect({ax, ay})}"
    end
  end

  # The estimator subscribes to the camera as the robot starts, and the hub
  # asks the driver to start capturing before that subscription returns. A
  # call through the driver therefore lands after the driver has answered, so
  # capture has started by the time this returns and `capture_frame/2` won't
  # be refused as not capturing.
  defp start_robot(robot) do
    start_supervised!(robot)
    :sys.get_state(BB.Process.whereis(robot, :camera))
    {:ok, _} = BB.subscribe(robot, @output_path)
  end
end
