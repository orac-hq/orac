defmodule OracWeb.Type do
  @moduledoc """
  The field for a text that goes to the television, eg into the search of an app.

  It stands on the remote in the place of the numbers, because what takes a text has none. It is the field and its
  arrow, and no words: a text that went is gone from the field, and a card says when the device did not take one
  (`OracWeb.Screens`). Only a screen reader hears more.

  A text can be a password. So one sentence says when Home Assistant keeps what goes through it (`Orac.KeptTexts`).
  """

  use OracWeb, :html

  import OracWeb.Parts

  alias OracWeb.SentText

  attr :room_id, :string,
    required: true,
    doc: "each room has a field of its own, so that no text goes to another room"

  attr :text, :map, required: true, doc: "as `Orac.House.Remote` gives it"

  attr :sent, :atom,
    required: true,
    doc: "what became of the last text: `nil`, `:doing`, `:ok` or `:failed`"

  attr :kept?, :boolean, required: true, doc: "whether Home Assistant keeps a text"
  attr :away?, :boolean, required: true, doc: "whether the device does not answer"

  def type(%{text: text} = assigns) do
    # While the device is only away, the sentence keeps its place. Else the keys above it would move.
    warns? = assigns.kept? and text.field != :closed
    text = if assigns.away?, do: %{text | field: :away}, else: text
    assigns = assign(assigns, warns?: warns?, text: text, shut?: text.field in [:closed, :away])

    ~H"""
    <form id={"type-#{@room_id}"} class="type" phx-hook="Type" data-field={@text.field}>
      <p id={"type-says-#{@room_id}"} class="type-says sr-only" aria-live="polite">
        {says(@text, @sent)}
      </p>
      <p :if={@warns?} id={"text-kept-#{@room_id}"} class="text-kept">
        Home Assistant keeps this text, also a password.
      </p>
      <div class="say">
        <div id={"text-field-#{@room_id}"} class="contents" phx-update="ignore">
          <textarea
            id={"text-#{@room_id}"}
            name="text"
            rows="1"
            maxlength={Orac.House.longest_text()}
            disabled={@shut?}
            aria-label="Type on the TV"
            aria-describedby={"text-kept-#{@room_id} type-says-#{@room_id}"}
            placeholder="Type on the TV"
            enterkeyhint="send"
            autocapitalize="off"
            autocomplete="off"
            autocorrect="off"
            spellcheck="false"
          ></textarea>
        </div>
        <.button_name action={:type} />
        <button type="submit" aria-label="Send" disabled={@sent == :doing or @shut?}>
          <.lamps :if={@sent == :doing} count={1} class="*:size-5 *:rounded-md" />
          <.icon :if={@sent != :doing} name="point_up" stroke={3} class="h-6" />
          <span class="button-name">Enter</span>
        </button>
      </div>
    </form>
    """
  end

  defp says(_text, :doing), do: "On its way"
  defp says(_text, :ok), do: "Sent"
  defp says(text, :failed), do: SentText.not_taken(text)
  defp says(%{field: :closed}, nil), do: "Open a search on the TV first."
  defp says(_text, nil), do: nil
end
