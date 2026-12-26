defmodule OracWeb.QrCodeTest do
  use ExUnit.Case, async: true

  alias OracWeb.QrCode

  # Apple's own generator made these squares of this text (`CIFilter.qrCodeGenerator`, level L). It is as long as a text can be
  # but for one byte, and Apple has picked the mask for it that Orac always has.
  @text "a phone reads this code from the screen of an administrator, and then it opens the house without an " <>
          "address that a person has to type"
  @by_apple """
  #######..#..#.#.#.####.#......##..#######
  #.....#.#.#.#..##.#.......###...#.#.....#
  #.###.#....#....#.#.###....##..#..#.###.#
  #.###.#.##...##..#..#.#..#..##..#.#.###.#
  #.###.#.....#.#..####.##....#..##.#.###.#
  #.....#.###..#.##.....#....##.#.#.#.....#
  #######.#.#.#.#.#.#.#.#.#.#.#.#.#.#######
  ..........#..........#.....##.###........
  #####.###...##.#.#......####.#.###.#.#.#.
  #..#.#...#.#....#.####.#..#.#.#######..##
  .#.#.##.#...#.##....#......####.##.##....
  .#.###.#.......##....##.....#.....####.#.
  #.#...#...#.######......###.##.#.#.#..##.
  ##..#..##....#..##.#.#.#....#.#######.#.#
  ..###.##..###.###.#.##..#.#####..#...#...
  .##....###.#...#.....#.##...#......#.#.#.
  ..#..###.#.###.###....#.###..#.#.....###.
  ###..#...#.#.#..#.####.#....#.#######.###
  .##.#.#...#.#######..#..#..#.....#.....#.
  #......#......##..#..#.##.#......#..##.##
  .#...#####..##.#.#....#..###.###......#.#
  #.##...#....#...##.##.##.#..#####.####.##
  .#...##...#....#.#....#.#..#.#.....##..#.
  .##....#.##....#..#..##....#.....#.##....
  #...####.##..##..#....#..##.##.....#..##.
  #.####...#.#....#.##.#.#.#..#.###.#######
  ##..#####...#..#.##..##..###..#.....###..
  #.#.#....##.#......###.##...#.#.##..##...
  #.....###...####.#.#..#.##.#.#........#..
  #........#.#..#.####.#.#....#..#.####..##
  #....##.#.#.#..#..#...#.#.##....##..#....
  #.##.#...##.#.##....##....###.#.#.#.##...
  #..#######..######......##.#.#..#####.#..
  ........##.##...##.##..#....#.###...#####
  #######.###.#.##.#..##.....#.#.##.#.#.#..
  #.....#........##....#.##..#...##...##.#.
  #.###.#.##...###.#..#.#.######..#####.###
  #.###.#.##.#.##...####.#....#.#..#...###.
  #.###.#.#.#..###.##.##.....##....##.#####
  #.....#.###.#...#....#..#..#....######.#.
  #######.##.####.##....#..##..###.#.####..
  """

  test "success: the squares are those of another maker of codes" do
    ours =
      for row <- QrCode.rows(@text), do: Enum.map_join(row, &if(&1 == 1, do: "#", else: "."))

    assert ours == String.split(@by_apple)
  end

  test "success: the path has each dark square, with an empty edge of 4 squares around them" do
    dark =
      for {row, y} <- @text |> QrCode.rows() |> Enum.with_index(4),
          {1, x} <- Enum.with_index(row, 4),
          into: MapSet.new(),
          do: {x, y}

    assert @text |> QrCode.path() |> drawn() == dark
    side = @text |> QrCode.rows() |> length()
    assert QrCode.view() == "0 0 #{side + 8} #{side + 8}"
  end

  # The squares of each piece of the path, eg `M4 4h7v1h-7z`.
  defp drawn(path) do
    for [_piece, x, y, wide] <- Regex.scan(~r/M(\d+) (\d+)h(\d+)v1h-\3z/, path),
        [x, y, wide] = Enum.map([x, y, wide], &String.to_integer/1),
        step <- 0..(wide - 1),
        into: MapSet.new(),
        do: {x + step, y}
  end

  test "invariant: a text fits up to the last byte that a code holds, and no further" do
    longest = String.duplicate("a", QrCode.holds())
    assert length(QrCode.rows(longest)) == length(QrCode.rows(@text))
    assert_raise FunctionClauseError, fn -> QrCode.rows(longest <> "a") end
  end
end
