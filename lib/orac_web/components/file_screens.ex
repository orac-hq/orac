defmodule OracWeb.FileScreens do
  @moduledoc """
  The page Files: the list of all files, and one file with its text and with what that makes (`OracWeb.Preview`).

  The list begins with what is wrong. Then each room has a tile for each of its things, and a push on one opens its file. Each
  message is that of the log, so the guide and the page use the same words.
  """

  use OracWeb, :html

  import OracWeb.Parts
  import OracWeb.Preview
  import OracWeb.Screens, only: [name_key: 1]

  alias OracWeb.{FileOwner, OpenFile}

  # ---- All files

  attr :all, :map, required: true, doc: "as `Orac.Editor.all/0` gives it"

  attr :settled, :map,
    required: true,
    doc:
      "what became of the last answer on a thing in two rooms, by the path of its file: `:changing`, or a sentence"

  def all_files(assigns) do
    {full, empty} = Enum.split_with(assigns.all.places, &(&1.things != []))
    empty = for room <- empty, room.files != [], do: room
    assigns = assign(assigns, full: full, empty: empty)

    ~H"""
    <.name_key to={:settings} label="Files, back to the settings" asks?={true}>Files</.name_key>
    <section id="files" class="rows">
      <div :if={@all.mistakes != []} id="mistakes" class="cards">
        <.mistake
          :for={{mistake, number} <- Enum.with_index(@all.mistakes, 1)}
          id={"mistake-#{number}"}
          mistake={mistake}
          owner={FileOwner.of(@all, mistake.path)}
        />
      </div>
      <section
        :for={room <- @full}
        id={"files-of-#{room.id}"}
        role="group"
        aria-label={room.name}
        class="row"
      >
        <.files_of_room room={room} />
        <div class="tiles">
          <.file_tile
            :for={thing <- room.things}
            path={hd(thing.files)}
            name={thing.name}
            shows?={thing.place in [:on_page, :gone]}
          />
        </div>
      </section>
      <div :if={@empty != []} class="empty-rooms">
        <.files_of_room :for={room <- @empty} room={room} />
      </div>
      <section :if={@all.types != []} id="types" role="group" aria-label="Types" class="row">
        <h2 class="row-name">Types</h2>
        <div class="tiles">
          <.file_tile :for={type <- @all.types} path={hd(type.files)} name={type.id} shows?={true} />
        </div>
      </section>
      <div :if={@all.differences != []} id="differences" class="cards">
        <.difference
          :for={difference <- @all.differences}
          difference={difference}
          became={@settled[difference.path]}
          read_only?={@all.read_only?}
        />
      </div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :mistake, :map, required: true
  attr :owner, FileOwner, required: true

  defp mistake(assigns) do
    ~H"""
    <button type="button" id={@id} class="card-file" {open(@mistake.path, @id, @mistake.line)}>
      <.sign mark={:failed} />
      <.whose owner={@owner} />
      <.icon name="more" class="h-6" />
      <span class="says-what">{@mistake.text}</span>
    </button>
    """
  end

  attr :owner, FileOwner, required: true

  defp whose(assigns) do
    ~H"""
    <span class="whose">{@owner.name} <span :if={@owner.room}>{@owner.room}</span></span>
    """
  end

  attr :room, :map, required: true

  # A room with no file of its own has a name and no key. Its panel is what most people look for.
  defp files_of_room(%{room: %{files: []}} = assigns) do
    ~H"""
    <h2 class="row-name">{@room.name}</h2>
    """
  end

  defp files_of_room(assigns) do
    assigns = assign(assigns, id: "own-files-of-#{assigns.room.id}")

    ~H"""
    <button
      type="button"
      id={@id}
      class={["room-key", if(@room.things == [], do: "bg-brick/25 text-quiet", else: "bg-brick/60")]}
      {open(List.last(@room.files), @id)}
    >
      <span class="line-clamp-2">{@room.name}</span>
    </button>
    """
  end

  attr :path, :string, required: true
  attr :name, :string, required: true
  attr :shows?, :boolean, required: true, doc: "whether a page of the house shows it"

  defp file_tile(assigns) do
    assigns = assign(assigns, id: "file-#{assigns.path}")

    ~H"""
    <.tile
      id={@id}
      name={@name}
      ring?={false}
      class={if not @shows?, do: "on-no-page"}
      aria-label={if not @shows?, do: "#{@name}, on no page"}
      {open(@path, @id)}
    />
    """
  end

  # `from` is the part that a person has pushed. The list comes back to it.
  defp open(path, from, line \\ nil) do
    %{
      "phx-click": "open",
      "phx-value-path": path,
      "phx-value-from": from,
      "phx-value-line": line
    }
  end

  attr :difference, :map, required: true
  attr :became, :any, required: true
  attr :read_only?, :boolean, required: true

  # In a folder that is read-only, Orac cannot move the file, but Home Assistant can still move the thing.
  defp difference(assigns) do
    ~H"""
    <div id={"difference-#{@difference.path}"} class="card-file">
      <p class="whose">Where is {@difference.name}?</p>
      <.trouble :if={is_binary(@became)}>{@became}</.trouble>
      <div class="answers">
        <.room_of_two
          difference={@difference}
          room={@difference.room}
          who="Orac"
          works?={@became != :changing}
        />
        <.room_of_two
          difference={@difference}
          room={@difference.there}
          who="Home Assistant"
          works?={@became != :changing and not @read_only?}
        />
      </div>
    </div>
    """
  end

  attr :difference, :map, required: true
  attr :room, :map, required: true
  attr :who, :string, required: true, doc: "who has the thing in this room"
  attr :works?, :boolean, required: true

  defp room_of_two(assigns) do
    ~H"""
    <button
      type="button"
      phx-click="settle"
      phx-value-path={@difference.path}
      phx-value-room={@room.id}
      disabled={not @works?}
      class={["tile", if(@works?, do: "bg-edge text-paper", else: "dim")]}
    >
      {@room.name} <small>{@who}</small>
    </button>
    """
  end

  slot :inner_block, required: true

  defp trouble(assigns) do
    ~H"""
    <.sign mark={:failed} />
    <span role="alert" class="says-what">{render_slot(@inner_block)}</span>
    """
  end

  # ---- One file

  attr :path, :string, required: true
  attr :owner, FileOwner, required: true
  attr :open, OpenFile, default: nil, doc: "or `nil` when Orac cannot read the file"
  attr :line, :string, default: nil, doc: "the line that comes into sight first"

  attr :others, :list,
    required: true,
    doc: "the mistakes that the text makes in other files, each with the owner of its file"

  attr :trouble, :string, default: nil, doc: "why the last push came to nothing"
  attr :read_only?, :boolean, required: true

  def one_file(assigns) do
    %{open: open, read_only?: read_only?} = assigns
    unsaved? = open != nil and OpenFile.unsaved?(open)

    assigns =
      assign(assigns,
        changes?: open != nil and open.mark != nil and not read_only?,
        unsaved?: unsaved?,
        mistakes: if(open, do: Enum.sort_by(open.check.mistakes, & &1.line), else: []),
        on_no_page?: FileOwner.on_no_page?(assigns.owner, open && open.check.shows)
      )

    ~H"""
    <.name_key to={:files} label={"#{@owner.name}, back to the files"} asks?={true}>
      <span class="device-name">
        <span id="file-owner">{@owner.name}</span>
        <span :if={@owner.room} class="device-room">{@owner.room}</span>
      </span>
    </.name_key>
    <section id="file" class="file">
      <div class="written">
        <.file_names :if={@owner.name != Path.basename(@path)} path={@path} files={@owner.files} />
        <.file_text
          :if={@open}
          open={@open}
          line={@line}
          mistakes={@mistakes}
          changes?={@changes?}
        />
        <div
          :if={@mistakes != [] or @others != [] or @trouble != nil or @on_no_page?}
          class="messages"
        >
          <div :for={mistake <- @mistakes} class="card-file">
            <.sign mark={:failed} />
            <span class="says-what">
              <b :if={mistake.line}>Line {OpenFile.now(@open, mistake.line) || mistake.line}:</b>
              {mistake.text}
            </span>
            <div :if={mistake.fix && @changes?} class="answers">
              <button
                type="button"
                phx-click="fix"
                phx-value-line={mistake.line}
                phx-value-fix={mistake.fix}
                class="tile bg-edge text-paper"
              >
                Fix it
              </button>
            </div>
          </div>
          <div :for={{owner, mistake} <- @others} class="card-file">
            <.sign mark={:failed} />
            <.whose owner={owner} />
            <span class="says-what">{mistake.text}</span>
          </div>
          <div :if={@trouble} id="trouble" class="card-file">
            <.trouble>{@trouble}</.trouble>
          </div>
          <div :if={@on_no_page?} id="on-no-page" class="card-file">
            <span class="says-what">{@owner.name} is on no page.</span>
            <div :if={@owner.show_it && not @read_only?} class="answers">
              <button type="button" id="show-it" phx-click="show_it" class="tile bg-edge text-paper">
                Show it
              </button>
            </div>
          </div>
        </div>
        <div :if={@changes?} class="file-keys">
          <button type="button" id="delete" phx-click="delete" class="tile bg-(--key) text-paper">
            Delete
          </button>
          <button
            type="button"
            id="save"
            phx-click="save"
            disabled={not @unsaved?}
            class={["tile", if(@unsaved?, do: "light bg-yellow text-ink", else: "dim")]}
          >
            Save
          </button>
        </div>
      </div>
      <.preview
        :if={@open && @open.check.shows}
        rooms={@open.check.rooms}
        shows={@open.check.shows}
        from_its_end?={OpenFile.ends_with_new?(@open)}
      />
    </section>
    """
  end

  attr :path, :string, required: true
  attr :files, :list, required: true

  # A thing with a panel of its own has two files.
  defp file_names(%{files: [_only_one]} = assigns) do
    ~H"""
    <p class="only-name">{Path.basename(@path)}</p>
    """
  end

  defp file_names(assigns) do
    ~H"""
    <div class="file-names">
      <button
        :for={file <- @files}
        type="button"
        id={"open-#{file}"}
        phx-click="open"
        phx-value-path={file}
        aria-current={file == @path && "page"}
        class={["file-name", file == @path && "light"]}
      >
        {Path.basename(file)}
      </button>
    </div>
    """
  end

  attr :open, OpenFile, required: true
  attr :line, :string, required: true
  attr :mistakes, :list, required: true
  attr :changes?, :boolean, required: true

  # The field belongs to the browser, so what a person types stays there, and it does not come back from here. The page only
  # says which lines have a colour, and assets/js/file_text.js does the rest.
  defp file_text(assigns) do
    wrong =
      for %{line: line} when line != nil <- assigns.mistakes, do: OpenFile.now(assigns.open, line)

    assigns =
      assign(assigns, wrong: Enum.filter(wrong, & &1), new: OpenFile.written(assigns.open))

    ~H"""
    <div
      id={"text-#{@open.path}"}
      class="file-text"
      phx-hook="FileText"
      phx-update="ignore"
      data-path={@open.path}
      data-line={@line}
      data-wrong={Enum.join(@wrong, " ")}
      data-new={Enum.join(@new, " ")}
    >
      <div class="text-lines" aria-hidden="true"></div>
      <textarea
        aria-label={Path.basename(@open.path)}
        data-mark={@open.mark}
        readonly={not @changes?}
        autocapitalize="off"
        autocomplete="off"
        autocorrect="off"
        spellcheck="false"
      >{Phoenix.HTML.Form.normalize_value("textarea", @open.put)}</textarea>
    </div>
    """
  end
end
