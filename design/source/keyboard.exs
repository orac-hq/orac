defmodule Orac.Keyboard do
  @moduledoc "The keyboard of a phone, in plain shapes, for an artboard on which a person types."
  use Phoenix.Component

  @rows [~w(q w e r t y u i o p), ~w(a s d f g h j k l), ~w(⇧ z x c v b n m ⌫)]

  def keyboard(assigns) do
    assigns = assign(assigns, rows: @rows)

    ~H"""
    <div class="keyboard">
      <div :for={row <- @rows}>
        <i :for={key <- row} class={key in ["⇧", "⌫"] && "wide"}>{key}</i>
      </div>
      <div><i class="wider">123</i><i class="space">space</i><i class="wider">return</i></div>
    </div>
    """
  end

  @doc "Its style. The place where the next letter goes is `.cursor`."
  def style do
    """

    .cursor { display: inline-block; width: 2px; height: 1.375rem; margin: 0 -1px; background: var(--color-yellow); vertical-align: -0.3125rem; }
    .keyboard { position: absolute; inset: auto 0 0; box-sizing: border-box; height: 291px; padding: 8px 4px 0; background: #2b2d2f; color: #fff; font-family: -apple-system, "SF Pro Text", Inter, sans-serif; font-weight: 400; }
    .keyboard > div { display: flex; justify-content: center; gap: 6px; height: 43px; margin-bottom: 11px; }
    .keyboard i { display: grid; flex: 0 1 33px; place-items: center; border-radius: 6px; background: #6b6e70; font-size: 22px; font-style: normal; }
    .keyboard .wide { flex-basis: 44px; background: #46494b; font-size: 18px; }
    .keyboard .wider { flex-basis: 92px; background: #46494b; font-size: 16px; }
    .keyboard .space { flex: 1; font-size: 16px; }
    """
  end
end
