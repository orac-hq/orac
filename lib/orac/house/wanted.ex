defmodule Orac.House.Wanted do
  @moduledoc """
  What a person asked of the lights and the plugs, as far as it is not done yet.

  There is one wish for each entity of Home Assistant, and a new one takes the place of the one before. A wish ends when
  the entity reports that it is so. With no such report after some seconds, a wish for on or off has failed. The tile says so
  until the next push, or until the thing does it after all. A wish for a level or a colour then just ends, and the light
  shows again what it says of itself. An entity that goes away has no wish any more.

  A push on a group brings a wish for each thing in it. It is on its way until each of them is done or has failed, and it
  has failed only when none of them did what it wanted.

  Sometimes an entity says already what a person asks for. Another wish can still be on its way to it, or it cannot say
  whether it is on. Then the wish ends when Home Assistant is done with the action.
  """

  alias Orac.{HomeAssistant, House.Key, House.Light}

  @typedoc """
  A wish for one entity.

  - `on?`: whether it goes on or off, or `nil` when only its level or its colour changes.
  - `by`: the ids of the things that a person pushed for it: the thing itself, and maybe a group.
  - `did`: those of them for which another entity has done its part.
  - `already?`: whether the entity said so already, so that only the end of the action counts.
  - `times`: how many wishes there were in a row. So each one has a time of its own.
  """
  @type wish :: %{
          on?: boolean() | nil,
          level: 1..100 | nil,
          colour: Key.t() | nil,
          progress: :changing | :failed,
          by: [String.t()],
          did: [String.t()],
          already?: boolean(),
          times: pos_integer()
        }

  @type t :: %{(entity :: String.t()) => wish()}

  @nothing %{level: nil, colour: nil, by: []}

  @doc "The wish that is on its way to this entity, or `nil`."
  @spec on_its_way(t(), String.t()) :: wish() | nil
  def on_its_way(wanted, entity) do
    case wanted do
      %{^entity => %{progress: :changing} = wish} -> wish
      _none_or_it_failed -> nil
    end
  end

  @doc "Takes in that an entity goes on or off. `report` is what it says now, and `by` are the things that a person pushed."
  @spec turn(t(), String.t(), boolean(), HomeAssistant.report(), by :: [String.t()]) :: t()
  def turn(wanted, entity, on?, report, by) do
    # The same wish once more also counts for those who had it before.
    by =
      case on_its_way(wanted, entity) do
        %{on?: ^on?, by: before} -> Enum.uniq(by ++ before)
        _another_or_none -> by
      end

    wish = %{on?: on?, level: nil, colour: nil, by: by, already?: report.state == word(on?)}
    put(wanted, entity, wish)
  end

  @doc "Takes in another level or another colour of a light. A light that is off, or that goes off, comes on with it."
  @spec change(t(), String.t(), Light.wish(), HomeAssistant.report(), by :: [String.t()]) :: t()
  def change(wanted, entity, new, report, by) do
    {comes_on?, before} =
      case on_its_way(wanted, entity) do
        nil -> {report.state != "on", @nothing}
        %{on?: false} -> {true, @nothing}
        %{on?: on?} = before -> {on? == true, before}
      end

    put(wanted, entity, %{
      on?: if(comes_on?, do: true),
      level: new.level || before.level,
      colour: new.colour || before.colour,
      by: Enum.uniq(by ++ before.by),
      already?: false
    })
  end

  defp put(wanted, entity, wish) do
    times = if last = wanted[entity], do: last.times + 1, else: 1
    Map.put(wanted, entity, Map.merge(wish, %{progress: :changing, did: [], times: times}))
  end

  defp word(true), do: "on"
  defp word(false), do: "off"

  @doc "Takes in what an entity says of itself."
  @spec hear(t(), String.t(), HomeAssistant.report()) :: t()
  def hear(wanted, entity, %{state: "unavailable"}), do: Map.delete(wanted, entity)

  def hear(wanted, entity, report) do
    case wanted do
      %{^entity => wish} -> hear(wanted, entity, wish, report)
      _nobody_asked -> wanted
    end
  end

  defp hear(wanted, entity, %{on?: nil} = wish, report) do
    if report.state != "on" or Light.does?(report, wish),
      do: Map.delete(wanted, entity),
      else: wanted
  end

  defp hear(wanted, entity, %{on?: on?} = wish, report) do
    cond do
      report.state != word(on?) -> put_in(wanted[entity].already?, false)
      wish.already? -> wanted
      not on? or Light.does?(report, wish) -> did(wanted, entity)
      # The light is on. Only its level or its colour is not there yet.
      true -> wanted |> did(entity) |> Map.put(entity, %{wish | on?: nil, progress: :changing})
    end
  end

  # The things that wanted this have got a part of it.
  defp did(wanted, entity) do
    {%{by: by}, others} = Map.pop!(wanted, entity)

    Map.new(others, fn {entity, wish} ->
      {entity, %{wish | did: Enum.uniq(wish.did ++ Enum.filter(by, &(&1 in wish.by)))}}
    end)
  end

  @doc "Takes in that Home Assistant is done with an action."
  @spec done(t(), HomeAssistant.action()) :: t()
  def done(wanted, %{entity: entity} = action) do
    case wanted do
      %{^entity => %{already?: true} = wish} ->
        if of?(action, wish), do: did(wanted, entity), else: wanted

      _a_report_says_it ->
        wanted
    end
  end

  @doc "Takes in that an entity did not take an action."
  @spec refuse(t(), HomeAssistant.action()) :: t()
  def refuse(wanted, %{entity: entity} = action) do
    case wanted do
      %{^entity => wish} -> if of?(action, wish), do: fail(wanted, entity, wish), else: wanted
      _nobody_waits -> wanted
    end
  end

  defp of?(%{service: service}, %{on?: on?}),
    do: String.ends_with?(service, if(on? == false, do: ".turn_off", else: ".turn_on"))

  defp fail(wanted, entity, %{on?: nil}), do: Map.delete(wanted, entity)

  defp fail(wanted, entity, wish),
    do: Map.put(wanted, entity, %{wish | progress: :failed, level: nil, colour: nil})

  @doc "Ends a wish that takes too long. One for something that the entity said already just ends."
  @spec give_up(t(), String.t()) :: t()
  def give_up(wanted, entity) do
    case wanted do
      %{^entity => %{already?: true}} -> Map.delete(wanted, entity)
      %{^entity => wish} -> fail(wanted, entity, wish)
      _it_ended -> wanted
    end
  end

  @doc "Takes in that a person wants these entities as they are. So a wish of before that failed says nothing any more."
  @spec forget_failed(t(), [String.t()]) :: t()
  def forget_failed(wanted, entities),
    do:
      Map.reject(wanted, fn {entity, %{progress: progress}} ->
        progress == :failed and entity in entities
      end)

  @doc "The wishes that wait for an answer, each with the number that tells it from the one before."
  @spec waits(t()) :: %{(entity :: String.t()) => {:power | :light, pos_integer()}}
  def waits(wanted) do
    for {entity, %{progress: :changing} = wish} <- wanted,
        into: %{},
        do: {entity, {if(wish.on? == nil, do: :light, else: :power), wish.times}}
  end

  @doc "How long such a wait may take, by the name of that time in `Orac.House.Server`."
  @spec time({:power | :light, pos_integer()}) :: atom()
  def time({:power, _times}), do: :tile_answer
  def time({:light, _times}), do: :light_answer

  @doc """
  How far the last push on this thing is, and whether it turns the thing on. It is `nil` when nothing of it is left to show.
  `entities` are the parts of the thing.
  """
  @spec progress(t(), id :: String.t(), entities :: [String.t()]) ::
          {:changing | :failed, on? :: boolean()} | nil
  def progress(wanted, id, entities) do
    wishes =
      for entity <- entities,
          %{on?: on?, by: by} = wish when on? != nil <- [wanted[entity]],
          id in by,
          do: wish

    case Enum.find(wishes, &(&1.progress == :changing)) || Enum.find(wishes, &(id not in &1.did)) do
      nil -> nil
      %{progress: progress, on?: on?} -> {progress, on?}
    end
  end
end
