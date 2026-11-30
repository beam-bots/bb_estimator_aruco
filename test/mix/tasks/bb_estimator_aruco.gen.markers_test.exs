# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule Mix.Tasks.BbEstimatorAruco.Gen.MarkersTest do
  use ExUnit.Case, async: false

  alias BB.Estimator.ArUco
  alias BB.Estimator.ArUco.MarkerFrames
  alias BB.Message
  alias BB.Message.Camera.Frame
  alias BB.Message.Vision.Fiducials
  alias BB.Message.Vision.Fiducials.Marker
  alias Mix.Tasks.BbEstimatorAruco.Gen.Markers

  setup do
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(shell) end)
  end

  describe "writing markers" do
    @tag :tmp_dir
    test "defaults to markers 0 to 3 of the estimator's default dictionary", %{tmp_dir: dir} do
      Markers.run(["--output", dir])

      for id <- 0..3 do
        path = Path.join(dir, "dict_4x4_50_#{id}.png")
        assert_received {:mix_shell, :info, ["Wrote " <> ^path]}
        # 400 pixels of marker, six cells across, so a 67 pixel border.
        assert {534, 534} = read(path).shape
      end

      assert_received {:mix_shell, :info,
                       ["Configure BB.Estimator.ArUco with `dictionary: :dict_4x4_50`" <> _]}

      assert dir |> File.ls!() |> length() == 4
    end

    @tag :tmp_dir
    test "names the dictionary in every file", %{tmp_dir: dir} do
      Markers.run(~w(-d dict_6x6_250 --ids 0,7,10..11 -s 80 -b 10 -o) ++ [dir])

      assert dir |> File.ls!() |> Enum.sort() ==
               ~w(dict_6x6_250_0.png dict_6x6_250_10.png dict_6x6_250_11.png dict_6x6_250_7.png)

      assert {100, 100} = read(Path.join(dir, "dict_6x6_250_7.png")).shape
    end

    @tag :tmp_dir
    test "creates the output directory", %{tmp_dir: dir} do
      output = Path.join([dir, "nested", "markers"])

      Markers.run(["--ids", "0", "--output", output])

      assert File.exists?(Path.join(output, "dict_4x4_50_0.png"))
    end

    @tag :tmp_dir
    test "surrounds the marker with a white border", %{tmp_dir: dir} do
      Markers.run(~w(--ids 0 --size 60 --border 10 --output) ++ [dir])

      pixels = dir |> Path.join("dict_4x4_50_0.png") |> read() |> Evision.Mat.to_binary()
      rows = for <<row::binary-size(80) <- pixels>>, do: row

      white_row = :binary.copy(<<255>>, 80)
      assert rows |> Enum.take(10) |> Enum.all?(&(&1 == white_row))
      assert rows |> Enum.take(-10) |> Enum.all?(&(&1 == white_row))
      assert Enum.all?(rows, &(binary_part(&1, 0, 10) == :binary.copy(<<255>>, 10)))
      assert rows |> Enum.at(10) |> binary_part(10, 60) == :binary.copy(<<0>>, 60)
    end

    @tag :tmp_dir
    test "tiles every marker onto a sheet when asked", %{tmp_dir: dir} do
      Markers.run(~w(--ids 0..4 --size 60 --border 10 --sheet --output) ++ [dir])

      sheet = Path.join(dir, "dict_4x4_50_sheet.png")
      assert_received {:mix_shell, :info, ["Wrote " <> ^sheet]}
      # Five markers in rows of three: two rows, the last padded with white.
      assert {160, 240} = read(sheet).shape
    end
  end

  describe "round trip through the detector" do
    @tag :tmp_dir
    test "a generated marker is detected with its ID", %{tmp_dir: dir} do
      Markers.run(~w(-d dict_5x5_100 --ids 42 --size 120 --border 20 -o) ++ [dir])

      assert [%Marker{id: 42}] = detect(Path.join(dir, "dict_5x5_100_42.png"), :dict_5x5_100)
    end

    @tag :tmp_dir
    test "every marker on a sheet is detected", %{tmp_dir: dir} do
      Markers.run(~w(--ids 0..3,7 --size 60 --border 10 --sheet -o) ++ [dir])

      ids = dir |> Path.join("dict_4x4_50_sheet.png") |> detect(:dict_4x4_50) |> Enum.map(& &1.id)
      assert Enum.sort(ids) == [0, 1, 2, 3, 7]
    end
  end

  describe "options" do
    test "an unknown dictionary is refused" do
      assert_raise Mix.Error, ~r/Unknown dictionary "dict_9x9_1"/, fn ->
        Markers.run(~w(--dictionary dict_9x9_1))
      end
    end

    test "an ID outside the dictionary is refused" do
      assert_raise Mix.Error, ~r/:dict_4x4_50 has 50 markers.*no 50, 51/, fn ->
        Markers.run(~w(--ids 48..51))
      end
    end

    test "malformed IDs are refused" do
      for ids <- ["a", "1,,2", "3..1", "-1", "1..", "1-3"] do
        assert_raise Mix.Error, ~r/Can't read --ids/, fn -> Markers.run(["--ids", ids]) end
      end
    end

    test "a size smaller than the marker's cells is refused" do
      assert_raise Mix.Error, ~r/--size 5 is too small/, fn -> Markers.run(~w(--size 5)) end
    end

    test "a negative border is refused" do
      assert_raise Mix.Error, ~r/--border -1 is negative/, fn -> Markers.run(~w(--border -1)) end
    end

    test "an unknown option is refused" do
      assert_raise Mix.Error, ~r/Unknown option --colour/, fn -> Markers.run(~w(--colour red)) end
    end

    test "a non-integer size is refused" do
      assert_raise Mix.Error, ~r/Invalid value "big" for --size/, fn ->
        Markers.run(~w(--size big))
      end
    end

    test "a stray argument is refused" do
      assert_raise Mix.Error, ~r/Unexpected argument "markers"/, fn ->
        Markers.run(~w(markers))
      end
    end
  end

  defp read(path), do: Evision.imread(path, flags: Evision.Constant.cv_IMREAD_GRAYSCALE())

  defp detect(path, dictionary) do
    image = read(path)
    {height, width} = image.shape
    {:ok, state} = ArUco.init(dictionary: dictionary)

    frame =
      Message.new!(Frame, :camera,
        format: {:raw, :I420},
        width: width,
        height: height,
        data: image |> Evision.Mat.to_binary() |> MarkerFrames.i420()
      )

    {:reply, [out: %Message{payload: %Fiducials{markers: markers}}], _state} =
      ArUco.handle_input(frame, state)

    markers
  end
end
