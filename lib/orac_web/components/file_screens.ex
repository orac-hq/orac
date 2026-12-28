defmodule OracWeb.FileScreens do
  @moduledoc """
  The page Files: the list of all files, and one file with its text and with what that makes (`OracWeb.Preview`).

  The list begins with what is wrong. Then each room has a tile for each of its things, and a push on one opens its file. While
  Home Assistant has a new camera in the room, the last tile is the way to its file. A push on the name of the room opens the page
  of the room, where a person can make a group, an activity and a camera. Each message is that of the log, so the guide and the
  page use the same words.
  """

  use OracWeb, :html

  import OracWeb.Parts
  import OracWeb.Preview
  import OracWeb.Screens, only: [name_key: 1]

  alias Orac.Files.Source
  alias Orac.KeptTexts
  alias OracWeb.{FileOwner, Language, NewFile, OpenFile}

  # ---- All files

  attr :all, :map, required: true, doc: "as `Orac.Editor.all/0` gives it"
  attr :language, :string, required: true, doc: "of the home, as `OracWeb.Language` has it"

  attr :settled, :map,
    required: true,
    doc:
      "what became of the last answer on a thing in two rooms, by the path of its file: `:changing`, or a sentence"

  attr :kept?, :boolean,
    required: true,
    doc:
      "whether Home Assistant keeps the texts that a person types on a TV of this house, as `Orac.KeptTexts` says"

  attr :trouble, :string, required: true, doc: "why the push on `Done` came to nothing, or `nil`"

  def all_files(%{all: all} = assigns) do
    new_cameras = if all.read_only?, do: [], else: all.new_cameras
    {full, empty} = Enum.split_with(all.places, &(&1.things != [] or &1.id in new_cameras))
    # The house is the first place. It can have a group before anything else belongs to all of it.
    house = Enum.take(all.places, 1)
    empty = for place <- empty, place.files != [] or place in house, do: place
    assigns = assign(assigns, full: full, empty: empty, new_cameras: new_cameras)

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
        <.files_of_room room={room} lang={Language.of_name(room.name, @language)} />
        <div class="tiles">
          <.file_tile
            :for={thing <- room.things}
            path={hd(thing.files)}
            name={thing.name}
            lang={Language.of_name(thing.name, @language)}
            shows?={thing.place in [:on_page, :gone]}
          />
          <.new_camera :if={room.id in @new_cameras} room={room} />
        </div>
      </section>
      <div :if={@empty != []} class="empty-rooms">
        <.files_of_room
          :for={room <- @empty}
          room={room}
          lang={Language.of_name(room.name, @language)}
          empty?={true}
        />
      </div>
      <section :if={@all.types != []} id="types" role="group" aria-label="Types" class="row">
        <h2 class="row-name">Types</h2>
        <div class="tiles">
          <.file_tile :for={type <- @all.types} path={hd(type.files)} name={type.id} shows?={true} />
        </div>
      </section>
      <div :if={@all.differences != [] or @kept?} id="differences" class="cards">
        <.difference
          :for={difference <- @all.differences}
          difference={difference}
          became={@settled[difference.path]}
          read_only?={@all.read_only?}
        />
        <.kept_texts :if={@kept?} trouble={@trouble} />
      </div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :mistake, :map, required: true
  attr :owner, FileOwner, required: true

  defp mistake(assigns) do
    ~H"""
    <button type="button" id={@id} class="card-file" {open(@mistake.path, @id, line: @mistake.line)}>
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
  attr :lang, :string, required: true
  attr :empty?, :boolean, default: false

  defp files_of_room(assigns) do
    assigns = assign(assigns, id: own_files(assigns.room))

    ~H"""
    <button
      type="button"
      id={@id}
      lang={@lang}
      class={["room-key", @empty? && "empty"]}
      {open(page_of(@room), @id)}
    >
      <span class="line-clamp-2">{@room.name}</span>
    </button>
    """
  end

  defp own_files(room), do: "own-files-of-#{room.id}"

  # The panel of a room is what most people look for. Without a file, the room has a page all the same.
  defp page_of(room), do: List.last(room.files) || room.id

  attr :room, :map, required: true

  # Once the camera has its file, this tile is gone. So the list comes back to the name of the room.
  defp new_camera(assigns) do
    ~H"""
    <.tile
      id={"new-camera-in-#{@room.id}"}
      name={NewFile.name(:camera)}
      ring?={false}
      {open(page_of(@room), own_files(@room), new: "camera")}
    />
    """
  end

  attr :path, :string, required: true
  attr :name, :string, required: true
  attr :lang, :string, default: nil
  attr :shows?, :boolean, required: true, doc: "whether a page of the house shows it"

  defp file_tile(assigns) do
    assigns = assign(assigns, id: "file-#{assigns.path}")

    ~H"""
    <.tile
      id={@id}
      name={@name}
      lang={@lang}
      ring?={false}
      class={[Source.by_ending(@path) == :activity && "activity", not @shows? && "on-no-page"]}
      aria-label={if not @shows?, do: "#{@name}, on no page"}
      {open(@path, @id)}
    />
    """
  end

  # The list comes back to `from`, mostly the part that a person has pushed. `query` is for the address.
  defp open(path, from, query \\ []) do
    %{
      "phx-click": "open",
      "phx-value-path": path,
      "phx-value-from": from,
      "phx-value-line": query[:line],
      "phx-value-new": query[:new]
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
      class={["tile", if(@works?, do: "bg-room text-paper", else: "dim")]}
    >
      {@room.name} <small>{@who}</small>
    </button>
    """
  end

  attr :trouble, :string, required: true

  # Orac cannot stop it, and it cannot see whether somebody did.
  defp kept_texts(assigns) do
    ~H"""
    <div id="kept-texts" class="card-file">
      <p class="says-what">
        Home Assistant keeps what you type on a TV. These lines in its configuration.yaml stop that after a restart. If it has
        recorder: already, add only the missing lines:
      </p>
      <pre id="lines-to-copy" class="to-copy" phx-no-format>{KeptTexts.lines()}</pre>
      <.trouble :if={@trouble}>{@trouble}</.trouble>
      <div class="answers">
        <button
          type="button"
          phx-click={JS.dispatch("copy-lines", to: "#lines-to-copy")}
          class="tile bg-edge text-paper"
        >
          Copy
        </button>
        <button type="button" phx-click="texts_stopped" class="tile bg-edge text-paper">Done</button>
      </div>
    </div>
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

  attr :path, :string, required: true, doc: "the address below `/files`"
  attr :owner, FileOwner, required: true
  attr :language, :string, required: true, doc: "as for `all_files/1`"

  attr :open, OpenFile,
    default: nil,
    doc: "or `nil` when Orac cannot read the file, and for a room with nothing in it"

  attr :new?, :boolean,
    required: true,
    doc: "whether it is the page of a file that is not there yet"

  attr :offers, :list, required: true, doc: "as `OracWeb.NewFile.offers/2` gives them"
  attr :line, :string, default: nil, doc: "the line that comes into sight first"

  attr :others, :list,
    required: true,
    doc: "the mistakes that the text makes in other files, each with the owner of its file"

  attr :trouble, :string, default: nil, doc: "why the last push came to nothing"
  attr :read_only?, :boolean, required: true

  # A room with no file of its own has an open file too, with the standard panel. Its page has only what that makes, until the
  # person wants to change it.
  def one_file(assigns) do
    %{open: open, owner: owner, read_only?: read_only?} = assigns
    text? = open != nil and (assigns.new? or not OpenFile.new?(open))
    {panel, for_the_room} = Enum.split_with(assigns.offers, &(&1 == "panel"))

    assigns =
      assign(assigns,
        text?: text?,
        name: text? && OpenFile.name(open),
        changes?: text? and OpenFile.changes?(open) and not read_only?,
        to_save?: text? and OpenFile.to_save?(open),
        mistakes: if(text?, do: Enum.sort_by(open.check.mistakes, & &1.line), else: []),
        on_no_page?: FileOwner.on_no_page?(owner, open && open.check.shows),
        panel?: panel != [],
        for_the_room: for_the_room
      )

    ~H"""
    <.name_key
      to={if @name, do: :room, else: :files}
      label={"#{@owner.name}, back to #{if @name, do: @owner.room, else: "the files"}"}
      lang={if @owner.kind != :type, do: Language.of_name(@owner.name, @language)}
      asks?={true}
    >
      <span class="device-name">
        <span id="file-owner">{@owner.name}</span>
        <span :if={@owner.room} class="device-room">{@owner.room}</span>
      </span>
    </.name_key>
    <section id="file" class="file">
      <div class="written">
        <.file_names
          :if={@owner.name != Path.basename(@path)}
          files={@owner.files}
          open={if @new?, do: @open.path, else: @path}
          panel?={@panel?}
        />
        <input
          :if={@name}
          type="text"
          id={"name-#{@open.field}"}
          class="its-name"
          phx-update="ignore"
          value={@name}
          placeholder="Name"
          aria-label="Name"
          enterkeyhint="done"
          autocapitalize="words"
          autocomplete="off"
          autocorrect="off"
          spellcheck="false"
        />
        <.file_text
          :if={@text?}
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
          <button
            :if={not @new?}
            type="button"
            id="delete"
            phx-click="delete"
            class="tile bg-(--key) text-paper"
          >
            Delete
          </button>
          <button
            type="button"
            id="save"
            phx-click="save"
            disabled={not @to_save?}
            class={["tile", if(@to_save?, do: "light bg-yellow text-ink", else: "dim")]}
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
      <div :if={@for_the_room != []} class="file-keys new-files">
        <button
          :for={what <- @for_the_room}
          type="button"
          id={"new-#{what}"}
          phx-click="new"
          phx-value-what={what}
          class="tile bg-(--key) text-paper"
        >
          {NewFile.name(what)}
        </button>
      </div>
    </section>
    """
  end

  attr :files, :list, required: true
  attr :open, :string, required: true, doc: "the path of the one that is open"
  attr :panel?, :boolean, required: true, doc: "whether a person can make a panel here"

  defp file_names(%{files: [_only_one], panel?: false} = assigns) do
    ~H"""
    <p class="only-name">{Path.basename(hd(@files))}</p>
    """
  end

  # A thing with a panel of its own has two files.
  defp file_names(%{files: [_one, _more | _others]} = assigns) do
    ~H"""
    <div class="file-names">
      <button
        :for={file <- @files}
        type="button"
        id={"open-#{file}"}
        phx-click={file != @open && "open"}
        phx-value-path={file}
        aria-current={file == @open && "page"}
        class={["file-name", file == @open && "light"]}
      >
        {Path.basename(file)}
      </button>
    </div>
    """
  end

  defp file_names(assigns) do
    ~H"""
    <div :if={@files != [] or @panel?} class="file-names">
      <p :for={file <- @files} class="only-name">{Path.basename(file)}</p>
      <button
        :if={@panel?}
        type="button"
        id="change-panel"
        phx-click="new"
        phx-value-what="panel"
        class="file-name"
      >
        Change the panel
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
      id={"text-#{@open.field}"}
      class="file-text"
      phx-hook="FileText"
      phx-update="ignore"
      data-path={OpenFile.id(@open)}
      data-line={@line}
      data-wrong={Enum.join(@wrong, " ")}
      data-new={Enum.join(@new, " ")}
    >
      <div class="text-lines" aria-hidden="true"></div>
      <textarea
        aria-label={if @open.path, do: Path.basename(@open.path), else: "Text"}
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
