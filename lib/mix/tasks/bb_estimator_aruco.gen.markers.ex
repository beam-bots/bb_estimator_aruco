# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule Mix.Tasks.BbEstimatorAruco.Gen.Markers do
  @shortdoc "Generates printable ArUco marker images"
  @moduledoc """
  Writes ArUco markers as PNG images, ready to print or show on a screen, from
  the same dictionaries `BB.Estimator.ArUco` detects.

  A marker is only detected by an estimator configured with the dictionary it
  was generated from, so generate them with the `dictionary:` you give the
  estimator.

  ## Usage

      mix bb_estimator_aruco.gen.markers [OPTIONS]

  ## Examples

  Markers 0 to 3 from the default dictionary, in the current directory:

      mix bb_estimator_aruco.gen.markers

  Markers 0, 1, 7 and 10 to 12 from `:dict_6x6_250`, 600 pixels across, into
  `markers/`, plus a sheet of all of them for printing:

      mix bb_estimator_aruco.gen.markers -d dict_6x6_250 --ids 0,1,7,10..12 \\
        --size 600 --output markers --sheet

  ## Options

    * `--dictionary`, `-d` - the dictionary, named as `BB.Estimator.ArUco`'s
      `:dictionary` option names it, without the colon. Defaults to the
      estimator's default, `dict_4x4_50`.
    * `--ids`, `-i` - the marker IDs: a comma-separated list of IDs and
      inclusive ranges, such as `0..3` or `0,1,7,10..12`. Defaults to `0..3`.
      Each must be less than the number of markers in the dictionary.
    * `--size`, `-s` - the marker's side in pixels, not counting the border.
      Defaults to 400.
    * `--border`, `-b` - the width in pixels of the white border around each
      marker. Defaults to one of the marker's cells, which is the least the
      detector needs. A narrower border only works if the marker is printed
      onto a white surface that supplies the rest.
    * `--output`, `-o` - the directory to write to, created if missing.
      Defaults to the current directory.
    * `--sheet` - also write every marker tiled onto a single image.

  ## Output

  Each marker is written to `<dictionary>_<id>.png`, such as
  `dict_4x4_50_7.png`, so markers from different dictionaries can't be
  confused. The sheet, if asked for, is `<dictionary>_sheet.png`, with its
  markers in ascending ID order, left to right and top to bottom.
  """

  use Mix.Task

  alias BB.Estimator.ArUco
  alias Evision.ArUco.Dictionary
  alias Evision.Constant

  @aliases [b: :border, d: :dictionary, i: :ids, o: :output, s: :size]
  @default_ids "0..3"
  @default_size 400
  @switches [
    border: :integer,
    dictionary: :string,
    ids: :string,
    output: :string,
    sheet: :boolean,
    size: :integer
  ]

  @impl Mix.Task
  def run(args) do
    options = parse!(args)
    File.mkdir_p!(options.output)

    markers = Enum.map(options.ids, &{&1, marker(options, &1)})

    for {id, image} <- markers do
      write!(options, "#{options.dictionary}_#{id}.png", image)
    end

    if options.sheet do
      write!(options, "#{options.dictionary}_sheet.png", sheet(Enum.map(markers, &elem(&1, 1))))
    end

    Mix.shell().info(
      "Configure BB.Estimator.ArUco with `dictionary: #{inspect(options.dictionary)}` to detect these."
    )
  end

  defp parse!(args) do
    case OptionParser.parse(args, strict: @switches, aliases: @aliases) do
      {opts, [], []} ->
        validate!(opts)

      {_opts, [argument | _], []} ->
        Mix.raise(
          "Unexpected argument #{inspect(argument)}. See `mix help bb_estimator_aruco.gen.markers`."
        )

      {_opts, _args, [{switch, nil} | _]} ->
        Mix.raise("Unknown option #{switch}. See `mix help bb_estimator_aruco.gen.markers`.")

      {_opts, _args, [{switch, value} | _]} ->
        Mix.raise("Invalid value #{inspect(value)} for #{switch}.")
    end
  end

  defp validate!(opts) do
    dictionary_name = dictionary_name!(opts[:dictionary])
    dictionary = ArUco.dictionary(dictionary_name)
    cells = Dictionary.get_markerSize(dictionary) + 2
    size = size!(Keyword.get(opts, :size, @default_size), cells)

    %{
      border: border!(Keyword.get(opts, :border, div(size + cells - 1, cells))),
      dictionary: dictionary_name,
      dictionary_ref: dictionary,
      ids: ids!(Keyword.get(opts, :ids, @default_ids), dictionary_name, marker_count(dictionary)),
      output: Keyword.get(opts, :output, "."),
      sheet: Keyword.get(opts, :sheet, false),
      size: size
    }
  end

  defp dictionary_name!(nil) do
    {:ok, defaults} = Spark.Options.validate([], ArUco.options_schema())
    Keyword.fetch!(defaults, :dictionary)
  end

  defp dictionary_name!(name) do
    case Enum.find(ArUco.dictionaries(), &(Atom.to_string(&1) == name)) do
      nil ->
        Mix.raise(
          "Unknown dictionary #{inspect(name)}. Choose one of: " <>
            Enum.join(ArUco.dictionaries(), ", ")
        )

      dictionary ->
        dictionary
    end
  end

  defp marker_count(dictionary) do
    {count, _bytes_per_rotation, _rotations} =
      dictionary |> Dictionary.get_bytesList() |> Map.fetch!(:shape)

    count
  end

  defp size!(size, cells) when size >= cells, do: size

  defp size!(size, cells),
    do:
      Mix.raise(
        "--size #{size} is too small: this dictionary's markers are #{cells} cells across."
      )

  defp border!(border) when border >= 0, do: border
  defp border!(border), do: Mix.raise("--border #{border} is negative.")

  defp ids!(spec, dictionary, count) do
    ids =
      spec
      |> String.split(",")
      |> Enum.flat_map(&id_or_range!(String.trim(&1), spec))
      |> Enum.sort()
      |> Enum.uniq()

    case Enum.filter(ids, &(&1 >= count)) do
      [] ->
        ids

      too_large ->
        Mix.raise(
          "#{inspect(dictionary)} has #{count} markers, numbered 0 to #{count - 1}, " <>
            "so it has no #{Enum.join(too_large, ", ")}."
        )
    end
  end

  defp id_or_range!(part, spec) do
    case Regex.run(~r/\A(\d+)(?:\.\.(\d+))?\z/, part, capture: :all_but_first) do
      [id] -> [String.to_integer(id)]
      [first, last] -> range!(String.to_integer(first), String.to_integer(last), spec)
      nil -> malformed_ids!(spec)
    end
  end

  defp range!(first, last, _spec) when first <= last, do: Enum.to_list(first..last)
  defp range!(_first, _last, spec), do: malformed_ids!(spec)

  @spec malformed_ids!(String.t()) :: no_return()
  defp malformed_ids!(spec) do
    Mix.raise(
      "Can't read --ids #{inspect(spec)}. Give IDs and ascending ranges separated by commas, " <>
        "such as 0..3 or 0,1,7,10..12."
    )
  end

  defp marker(options, id) do
    options.dictionary_ref
    |> Evision.ArUco.generateImageMarker(id, options.size)
    |> Evision.copyMakeBorder(
      options.border,
      options.border,
      options.border,
      options.border,
      Constant.cv_BORDER_CONSTANT(),
      value: {255}
    )
  end

  defp sheet([first | _] = images) do
    columns = images |> length() |> :math.sqrt() |> ceil()
    blank = Evision.Mat.full(first.shape, 255, {:u, 8})

    images
    |> Enum.chunk_every(columns, columns, Stream.repeatedly(fn -> blank end))
    |> Enum.map(&Evision.hconcat/1)
    |> Evision.vconcat()
  end

  defp write!(options, filename, image) do
    path = Path.join(options.output, filename)

    if Evision.imwrite(path, image) do
      Mix.shell().info("Wrote #{path}")
    else
      Mix.raise("Couldn't write #{path}.")
    end
  end
end
