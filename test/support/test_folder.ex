defmodule Orac.TestFolder do
  @moduledoc "The folder with the files of a house, for a test that writes them as a person does."

  import ExUnit.Callbacks, only: [on_exit: 1]

  @doc "Writes these files, each by its path in the folder."
  def write(folder, files), do: for({path, text} <- files, do: write(folder, path, text))

  @doc "Writes one file, and the folders that it needs."
  def write(folder, path, text) do
    file = Path.join(folder, path)
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, text)
  end

  @doc """
  What the disk says of this file: it stays the same as long as nobody writes to it. The time when somebody read it last is
  not in it, because each start of Orac reads the files.
  """
  def stat(folder, path), do: %{File.stat!(Path.join(folder, path)) | atime: nil}

  @doc """
  What `process` does with the names of files while `work` runs, in its order: `{:named, file}` for a file that gets its name, and
  `{:kept, folder}` for a folder whose names go to the disk. No test can take the power away, so this shows what is safe then.
  """
  def names(process, work) do
    session = :trace.session_create(:orac_test_folder, self(), [])
    calls = [make_link: 2, rename: 2, open: 2, sync: 1]
    for {name, arity} <- calls, do: :trace.function(session, {:file, name, arity}, true, [])
    :trace.process(session, process, true, [:call])
    work.()
    names = names(process, :trace.delivered(session, process), nil)
    :trace.session_destroy(session)
    names
  end

  defp names(process, all, opened) do
    receive do
      {:trace, ^process, :call, {:file, :open, [opened, _modes]}} ->
        names(process, all, opened)

      {:trace, ^process, :call, {:file, :sync, [_opened]}} ->
        [{:kept, opened} | names(process, all, nil)]

      {:trace, ^process, :call, {:file, _new_name, [_file, name]}} ->
        [{:named, name} | names(process, all, nil)]

      {:trace_delivered, ^process, ^all} ->
        []
    end
  end

  @doc "Nobody can write into this folder until the test is over."
  def read_only(folder) do
    File.chmod!(folder, 0o500)
    on_exit(fn -> File.chmod!(folder, 0o700) end)
  end
end
