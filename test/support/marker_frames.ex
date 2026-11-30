# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.Estimator.ArUco.MarkerFrames do
  @moduledoc """
  Raw `:I420` frames with ArUco markers drawn on a white canvas, for feeding
  through `BB.Camera.Synthetic`'s `:frames` option.

  The canvas is greyscale, so a frame is its Y plane followed by neutral (128)
  U and V planes.
  """

  alias BB.Estimator.ArUco

  @width 320
  @height 240

  @typedoc "`{dictionary, id, side_in_pixels, {left, top}}`"
  @type placement ::
          {atom(), non_neg_integer(), pos_integer(), {non_neg_integer(), non_neg_integer()}}

  @doc "Frame width in pixels."
  @spec width() :: pos_integer()
  def width, do: @width

  @doc "Frame height in pixels."
  @spec height() :: pos_integer()
  def height, do: @height

  @doc """
  An I420 frame with each marker drawn where its placement says. Placements
  must not overlap, and each must leave a white quiet zone around its marker.
  """
  @spec frame([placement()]) :: binary()
  def frame(placements) do
    images = Enum.map(placements, &render/1)

    luma =
      for y <- 0..(@height - 1), into: <<>> do
        row(images, y)
      end

    i420(luma)
  end

  @doc """
  An I420 frame from a greyscale image's pixels: the Y plane as given, then
  neutral U and V planes.
  """
  @spec i420(binary()) :: binary()
  def i420(luma), do: luma <> :binary.copy(<<128>>, div(byte_size(luma), 2))

  @doc """
  The corners a marker drawn at `placement` should be found at: the centres
  of its outermost pixels, top-left, top-right, bottom-right, bottom-left.
  """
  @spec expected_corners(placement()) :: [{float(), float()}]
  def expected_corners({_dictionary, _id, side, {left, top}}) do
    right = left + side - 1.0
    bottom = top + side - 1.0
    [{left / 1, top / 1}, {right, top / 1}, {right, bottom}, {left / 1, bottom}]
  end

  defp render({dictionary, id, side, {left, top}}) do
    pixels =
      dictionary
      |> ArUco.dictionary()
      |> Evision.ArUco.generateImageMarker(id, side)
      |> Evision.Mat.to_binary()

    %{pixels: pixels, side: side, left: left, top: top}
  end

  defp row(images, y) do
    images
    |> Enum.filter(&(y >= &1.top and y < &1.top + &1.side))
    |> Enum.sort_by(& &1.left)
    |> Enum.reduce({<<>>, 0}, fn image, {acc, x} ->
      white = :binary.copy(<<255>>, image.left - x)
      span = binary_part(image.pixels, (y - image.top) * image.side, image.side)
      {acc <> white <> span, image.left + image.side}
    end)
    |> then(fn {acc, x} -> acc <> :binary.copy(<<255>>, @width - x) end)
  end
end
