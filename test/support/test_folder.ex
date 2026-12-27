defmodule Orac.TestFolder do
  @moduledoc "The folder with the files of a house, for a test that writes them as a person does."

  import ExUnit.Callbacks, only: [on_exit: 1, start_supervised!: 2]

  # What `on_disk/3` looks at.
  @calls [
    write_file: 3,
    change_mode: 2,
    change_owner: 2,
    change_group: 2,
    make_link: 2,
    rename: 2,
    open: 2,
    sync: 1
  ]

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
  What `work` does on the disk, in its order, of these kinds:

  - `{:text, file, text}`: a file gets this text.
  - `{:kept, place}`: the text of this file is on the disk now, or each name in this folder is.
  - `{:named, file}`: a file gets its name.
  - `{:rights, file, mode}`, `{:owner, file, user}` and `{:group, file, group}`: who can read it, and who can change it.

  No test can take the power away, or be another user. So this shows what is safe then.
  """
  def on_disk(kinds, work) do
    worker = start_supervised!({Agent, fn -> nil end}, id: make_ref())
    on_disk(worker, kinds, fn -> Agent.get(worker, fn nil -> work.() end, :infinity) end)
  end

  @doc "The same for what this process does while `work` runs."
  def on_disk(process, kinds, work) do
    session = :trace.session_create(:orac_test_folder, self(), [])
    for {name, arity} <- @calls, do: :trace.function(session, {:file, name, arity}, true, [])
    :trace.process(session, process, true, [:call])
    work.()
    calls = calls(process, :trace.delivered(session, process))
    :trace.session_destroy(session)

    {steps, _opened} = Enum.flat_map_reduce(calls, nil, &steps/2)
    for step <- steps, elem(step, 0) in kinds, do: step
  end

  defp calls(process, all) do
    receive do
      {:trace, ^process, :call, {:file, name, arguments}} ->
        [{name, arguments} | calls(process, all)]

      {:trace_delivered, ^process, ^all} ->
        []
    end
  end

  # The names of a folder go to the disk through the folder that is open then.
  defp steps({:open, [place, _modes]}, _opened), do: {[], place}
  defp steps({:sync, [_opened]}, place), do: {[{:kept, place}], nil}

  defp steps({:write_file, [file, text, modes]}, opened) do
    kept = if :sync in modes, do: [{:kept, file}], else: []
    {[{:text, file, IO.iodata_to_binary(text)} | kept], opened}
  end

  defp steps({:change_mode, [file, mode]}, opened), do: {[{:rights, file, mode}], opened}
  defp steps({:change_owner, [file, user]}, opened), do: {[{:owner, file, user}], opened}
  defp steps({:change_group, [file, group]}, opened), do: {[{:group, file, group}], opened}
  defp steps({_new_name, [_file, name]}, opened), do: {[{:named, name}], opened}

  @doc "Nobody can write into this folder until the test is over."
  def read_only(folder) do
    File.chmod!(folder, 0o500)
    on_exit(fn -> File.chmod!(folder, 0o700) end)
  end
end
