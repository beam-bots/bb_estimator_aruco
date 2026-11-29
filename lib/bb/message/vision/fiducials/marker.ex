# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.Message.Vision.Fiducials.Marker do
  @moduledoc """
  One fiducial marker found in a frame: its ID within the dictionary it was
  detected with, and its four corners.

  See `BB.Message.Vision.Fiducials` for what the corners' coordinates and
  order mean.
  """

  defstruct [:id, :corners]

  @typedoc "A point in pixel coordinates: `x` rightwards, `y` downwards."
  @type point :: {float(), float()}

  @type t :: %__MODULE__{
          id: non_neg_integer(),
          corners: [point()]
        }

  @doc """
  Whether `value` is a marker with a non-negative integer ID and exactly four
  `{x, y}` float corners.
  """
  @spec valid?(term()) :: boolean()
  def valid?(%__MODULE__{id: id, corners: [_, _, _, _] = corners})
      when is_integer(id) and id >= 0,
      do: Enum.all?(corners, &point?/1)

  def valid?(_value), do: false

  defp point?({x, y}) when is_float(x) and is_float(y), do: true
  defp point?(_value), do: false
end
