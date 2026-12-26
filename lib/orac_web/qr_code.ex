defmodule OracWeb.QrCode do
  @moduledoc """
  A QR code with a text in it, eg a link that a phone reads from the screen (ISO/IEC 18004).

  Orac needs one size only: version 6, which has 41 by 41 squares. Its level of error correction is the lowest one, L, because
  a screen has no dirt and no folds. So it holds 134 bytes. The standard has eight masks, which change some of the squares so
  that no large part of a code is all dark or all light. Each code of Orac has the same one, and a reader finds in the code
  which one that is.
  """
  import Bitwise

  @holds 134
  @last 40

  # Two blocks, each with this many bytes of the text and of its correction.
  @block 68
  @corrects 18

  # The level L, and the mask 2, in which each third column changes. The standard gives these 15 bits for the two.
  @format 0b111110110101010

  # The powers of 2 in the field with 256 elements that the standard uses, and the way back.
  @powers 1
          |> Stream.iterate(&if(&1 < 128, do: 2 * &1, else: bxor(2 * &1, 0x11D)))
          |> Enum.take(255)
  @power @powers |> Enum.with_index() |> Map.new(fn {x, n} -> {n, x} end)
  @log @powers |> Enum.with_index() |> Map.new()

  @doc "The longest text, in bytes."
  @spec holds() :: pos_integer()
  def holds, do: @holds

  @doc "The view of an SVG with the code. A code needs an empty edge, and here it is 4 squares wide."
  @spec view() :: String.t()
  def view, do: "0 0 #{@last + 9} #{@last + 9}"

  @doc "The dark squares as a path in that view."
  @spec path(text :: String.t()) :: String.t()
  def path(text) do
    for row <- rows(text), reduce: {4, []} do
      {y, path} -> {y + 1, [path | dark(row, y)]}
    end
    |> elem(1)
    |> IO.iodata_to_binary()
  end

  defp dark(row, y) do
    row
    |> Enum.with_index(4)
    |> Enum.chunk_by(fn {bit, _x} -> bit end)
    |> Enum.filter(&match?([{1, _x} | _more], &1))
    |> Enum.map(fn [{1, x} | _more] = run -> "M#{x} #{y}h#{length(run)}v1h-#{length(run)}z" end)
  end

  @doc "The squares, row by row. A dark one is 1."
  @spec rows(text :: String.t()) :: [[0 | 1]]
  def rows(text) when byte_size(text) <= @holds do
    fixed = fixed()
    bits = for <<bit::1 <- text |> blocks() |> with_corrections()>>, do: bit

    free =
      for {right, way} <- Enum.zip(columns(), Stream.cycle([@last..0//-1, 0..@last])),
          row <- way,
          column <- [right, right - 1],
          not is_map_key(fixed, {row, column}),
          do: {row, column}

    # Some squares are left at the end. They are 0 before the mask.
    squares =
      for {{_row, column} = place, bit} <- Enum.zip(free, Stream.concat(bits, Stream.cycle([0]))),
          into: fixed,
          do: {place, if(rem(column, 3) == 0, do: 1 - bit, else: bit)}

    for row <- 0..@last, do: for(column <- 0..@last, do: squares[{row, column}])
  end

  # Two columns at a time, from the right. The column 6 has no place for the text.
  defp columns, do: Enum.concat(@last..8//-2, 5..1//-2)

  # ---- The text and its correction

  # 4 says that bytes come, and then their number. What is left has the two bytes that the standard names.
  defp blocks(text) do
    text = <<4::4, byte_size(text)::8, text::binary, 0::4>>
    left = 2 * @block - byte_size(text)
    <<first::binary-size(@block), second::binary>> = text <> fill(left)
    [first, second]
  end

  defp fill(left), do: [0xEC, 0x11] |> Stream.cycle() |> Enum.take(left) |> :binary.list_to_bin()

  # The first byte of each block, the second byte of each, and so on.
  defp with_corrections(blocks) do
    blocks = Enum.map(blocks, &:binary.bin_to_list/1)
    corrections = Enum.map(blocks, &correction/1)

    [blocks, corrections]
    |> Enum.map(&Enum.zip_with(&1, fn each -> each end))
    |> IO.iodata_to_binary()
  end

  # What is left when the block, as a polynomial, is divided by the one of the standard.
  defp correction(block) do
    [1 | divisor] = divisor()

    Enum.reduce(block, List.duplicate(0, @corrects), fn byte, [first | rest] ->
      factor = bxor(byte, first)
      Enum.zip_with(rest ++ [0], divisor, &bxor(&1, times(&2, factor)))
    end)
  end

  # (x - 1)(x - 2)(x - 4) and so on, one for each byte of the correction.
  defp divisor do
    Enum.reduce(0..(@corrects - 1), [1], fn n, divisor ->
      Enum.zip_with(divisor ++ [0], [0 | divisor], &bxor(&1, times(&2, @power[n])))
    end)
  end

  defp times(0, _y), do: 0
  defp times(_x, 0), do: 0
  defp times(x, y), do: @power[rem(@log[x] + @log[y], 255)]

  # ---- What is in each code of this size

  defp fixed do
    [timing(), eye(3, 3), eye(3, @last - 3), eye(@last - 3, 3), small_eye(34, 34), format()]
    |> Enum.concat()
    |> Map.new()
  end

  # The three large squares, each with a light edge around it.
  defp eye(row, column) do
    for down <- -4..4, right <- -4..4, (row + down) in 0..@last, (column + right) in 0..@last do
      ring = max(abs(down), abs(right))
      {{row + down, column + right}, if(ring in [2, 4], do: 0, else: 1)}
    end
  end

  defp small_eye(row, column) do
    for down <- -2..2, right <- -2..2 do
      ring = max(abs(down), abs(right))
      {{row + down, column + right}, 1 - rem(ring, 2)}
    end
  end

  # The two dotted lines between the large squares.
  defp timing do
    for at <- 0..@last, place <- [{6, at}, {at, 6}], do: {place, 1 - rem(at, 2)}
  end

  # The level and the mask stand there twice, and beside them one square that is always dark.
  defp format do
    bits = for <<(bit::1 <- <<@format::15>>)>>, do: bit

    beside_the_first_eye =
      for(column <- [0, 1, 2, 3, 4, 5, 7, 8], do: {8, column}) ++
        for row <- [7, 5, 4, 3, 2, 1, 0], do: {row, 8}

    beside_the_others =
      for(row <- @last..34//-1, do: {row, 8}) ++ for column <- 33..@last, do: {8, column}

    [{{33, 8}, 1} | Enum.zip(beside_the_first_eye, bits) ++ Enum.zip(beside_the_others, bits)]
  end
end
