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
end
