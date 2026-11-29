# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.Error.Invalid.Vision.CornerOutsideFrame do
  @moduledoc """
  A marker's corner lies outside the frame the marker is said to be found in.

  A detector only reports what it can see, so a corner outside the frame
  means the coordinates and the dimensions disagree - most often corners
  scaled for a different frame size, or width and height swapped - and a
  consumer would place the marker in the wrong part of the image. So the
  message is refused rather than built.
  """
  use BB.Error,
    class: :invalid,
    fields: [:id, :corner, :width, :height]

  @type t :: %__MODULE__{
          id: non_neg_integer(),
          corner: {float(), float()},
          width: pos_integer(),
          height: pos_integer()
        }

  defimpl BB.Error.Severity do
    def severity(_), do: :error
  end

  def message(error) do
    "Marker #{error.id} has a corner at #{inspect(error.corner)}, outside its " <>
      "#{error.width}x#{error.height} frame."
  end
end
