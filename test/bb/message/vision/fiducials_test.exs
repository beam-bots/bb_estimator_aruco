# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.Message.Vision.FiducialsTest do
  use ExUnit.Case, async: true

  alias BB.Message
  alias BB.Message.Vision.Fiducials
  alias BB.Message.Vision.Fiducials.Marker

  @corners [{100.0, 50.0}, {159.0, 50.0}, {159.0, 109.0}, {100.0, 109.0}]

  test "builds with markers" do
    assert {:ok, %Message{frame_id: :camera, payload: %Fiducials{markers: [%Marker{id: 7}]}}} =
             Fiducials.new(:camera,
               width: 320,
               height: 240,
               markers: [%Marker{id: 7, corners: @corners}]
             )
  end

  test "builds with no markers" do
    assert {:ok, %Message{payload: %Fiducials{markers: []}}} =
             Fiducials.new(:camera, width: 320, height: 240, markers: [])
  end

  test "refuses a marker without exactly four corners" do
    assert {:error, error} =
             Fiducials.new(:camera,
               width: 320,
               height: 240,
               markers: [%Marker{id: 7, corners: Enum.take(@corners, 3)}]
             )

    assert Exception.message(error) =~ "element 0"
  end

  test "refuses integer corners" do
    assert {:error, _} =
             Fiducials.new(:camera,
               width: 320,
               height: 240,
               markers: [%Marker{id: 7, corners: [{100, 50}, {159, 50}, {159, 109}, {100, 109}]}]
             )
  end

  test "refuses a negative ID" do
    assert {:error, _} =
             Fiducials.new(:camera,
               width: 320,
               height: 240,
               markers: [%Marker{id: -1, corners: @corners}]
             )
  end

  test "refuses a corner outside the frame" do
    assert {:error, %BB.Error.Invalid.Vision.CornerOutsideFrame{id: 7, corner: {159.0, 50.0}}} =
             Fiducials.new(:camera,
               width: 120,
               height: 240,
               markers: [%Marker{id: 7, corners: @corners}]
             )
  end

  test "accepts corners on the frame's outermost pixels" do
    corners = [{-0.5, -0.5}, {319.5, -0.5}, {319.5, 239.5}, {-0.5, 239.5}]

    assert {:ok, _} =
             Fiducials.new(:camera,
               width: 320,
               height: 240,
               markers: [%Marker{id: 7, corners: corners}]
             )
  end

  test "refuses something that isn't a marker" do
    assert {:error, _} =
             Fiducials.new(:camera,
               width: 320,
               height: 240,
               markers: [%{id: 7, corners: @corners}]
             )
  end

  describe "drawn over the frame" do
    alias BB.Camera.Annotation
    alias BB.Camera.Annotation.{Circle, Layer, Points, Text}
    alias BB.Robot.Units

    test "is a layer the size of the frame" do
      assert Annotation.impl_for(fiducials([]))
      assert %Layer{width: 320, height: 240} = Annotation.layer(fiducials([]))
    end

    test "lives for a few frame intervals after capture" do
      assert %Layer{lifetime: lifetime} = Annotation.layer(fiducials([]))
      assert Units.to_nanoseconds(lifetime) == 250_000_000
    end

    test "draws nothing when nothing was found, which clears the layer" do
      assert %Layer{primitives: []} = Annotation.layer(fiducials([]))
    end

    test "outlines each marker, labels it, and marks its first corner" do
      marker = %Marker{id: 7, corners: @corners}

      assert %Layer{
               primitives: [
                 %Points{type: :line_loop, points: outline},
                 %Circle{position: first_corner},
                 %Text{text: "7", position: label}
               ]
             } = Annotation.layer(fiducials([marker]))

      assert outline == [{100.5, 50.5}, {159.5, 50.5}, {159.5, 109.5}, {100.5, 109.5}]
      assert first_corner == {100.5, 50.5}
      assert label == {130.0, 80.0}
    end

    test "draws every marker" do
      markers = [%Marker{id: 1, corners: @corners}, %Marker{id: 2, corners: @corners}]

      assert %Layer{primitives: primitives} = Annotation.layer(fiducials(markers))
      assert ["1", "2"] = for(%Text{text: text} <- primitives, do: text)
    end

    test "moves corners from pixel centres to the annotation origin at a pixel's corner" do
      corners = [{-0.5, -0.5}, {319.5, -0.5}, {319.5, 239.5}, {-0.5, 239.5}]

      assert %Layer{primitives: [%Points{points: outline} | _]} =
               Annotation.layer(fiducials([%Marker{id: 0, corners: corners}]))

      assert outline == [{0.0, 0.0}, {320.0, 0.0}, {320.0, 240.0}, {0.0, 240.0}]
    end

    defp fiducials(markers) do
      {:ok, message} = Fiducials.new(:camera, width: 320, height: 240, markers: markers)
      message.payload
    end
  end
end
