defmodule Orac.Chat.AfterARingTest do
  use ExUnit.Case, async: true

  import Orac.TestForms

  alias Orac.Chat.AfterARing

  # In each place of a conversation.
  @sleep """
  Snooze.
  Snooze for ten minutes
  Snooze the alarm
  Can you snooze?
  Hit snooze, please
  Let me sleep a bit longer, please
  I'd like to sleep longer
  I want to stay in bed a little longer
  Let me stay in bed for ten more minutes
  I'll get up later
  Turn on the ceiling light, I need a little more sleep
  Turn on the ceiling light and let me sleep a bit longer
  Turn on the ceiling light, and snooze for half an hour
  Turn off the lamp, I need a little more sleep
  Turn off the lamp and let me sleep
  Turn on the light because I need a little more sleep
  Turn the light off while I sleep
  Can't I sleep a bit longer?
  Is it OK if I sleep ten more minutes?
  I don't want to get up. One more minute!
  I don't want to get up, let me sleep
  Stop, let me sleep
  No, let me sleep!
  I need my sleep
  I haven't had enough sleep
  Just let me doze a bit
  Go away, I want to sleep
  I need a little more sleep
  More sleep
  Sleep
  Shh, I'm trying to sleep
  Will you let me sleep?
  Leave me alone
  Oh, leave me alone!
  Let me be
  Leave me in peace
  Hush
  Shush
  I'm exhausted
  I need some rest
  I'm never getting up
  I'm not up yet
  I'm not ready to get up
  I need a bit of extra sleep
  We want to sleep until nine
  Let us sleep
  I'm gonna sleep some more
  I wanna sleep
  I'm trying to sleep
  Let me lie in for another hour
  I could do with some more sleep
  I've got to sleep some more
  I need to sleep until the kids are home
  I'd rather sleep
  I'll sleep until Ada calls
  Can I sleep until Ada is up?
  Go back to sleep
  I'm sleeping
  I'm snoozing
  I'm dozing
  Let me have a nap
  I'm very tired
  Not enough sleep
  Turn on the lamp but snooze for ten minutes
  Go away
  Shut up
  Be quiet
  Shh
  I'm tired
  I'm so tired
  I'm still sleepy
  I'm still asleep
  I'm not awake yet
  I'm not ready
  I don't want to get up
  I'm not getting up
  I can't get up
  I'm going back to sleep
  Back to bed
  Let me sleep in on my day off
  I want to sleep until Ada wakes up
  Just resting my eyes for a minute
  I didn't get enough sleep
  Is it OK if I sleep a bit longer?
  Shut up and come back in a bit
  I'm so tired, give me a moment
  Let me lie in
  Can I lie in?
  Let me have a lie-in
  Why not sleep a bit longer
  I don't mind sleeping a bit longer
  Do you mind if I sleep a bit longer?
  Never mind, I'm tired
  No go back to sleep
  I haven't slept enough
  I didn't sleep enough
  We're tired
  We're still in bed
  Let us lie in
  I'm lying in today
  I'd love a lie-in
  Snooze it until I'm back
  Come on, let me sleep
  Please don't wake me yet
  Don't wake me yet
  Don't wake me now
  Don't bother me now
  Don't make me get up
  I don't feel like getting up
  I don't feel like getting out of bed
  I won't get up yet
  It's Sunday, let me sleep
  It's Sunday let me sleep
  Let me rest
  Let me rest for a bit
  I'm still in bed
  I want to go back to bed
  I'm so sleepy
  So sleepy
  So tired
  Too tired
  I'm too tired to get up
  I'm too tired for this
  Need more sleep
  Need sleep
  Want to sleep
  Not in the mood to get up
  I'm staying in bed
  Staying in bed
  What if I sleep another ten minutes?
  How about I sleep another ten minutes?
  I do not want to get up
  I did not get enough sleep
  I have not slept enough
  I will not get up yet
  I cannot get up
  I am still in bed
  I've barely slept
  I hardly slept
  I'm knackered
  Let me nod off again
  I want to drift off again
  I need more kip
  I'm staying under the covers
  Let me stay under the duvet until the coffee's ready
  We can sleep till nine
  Let's sleep a bit longer
  Let me sleep off this cold
  Let me sleep on, please
  I'm sleeping in
  I just want to sleep on
  Let me lie here a bit longer
  I can't stay awake
  I can't keep my eyes open
  Do I have to?
  Do I really have to get up already?
  I refuse to get up
  I don't want to wake up
  I'm not even awake
  Bugger off for a bit
  Get lost
  Go quiet, please
  Keep quiet
  Ada isn't awake yet, so I'm not getting up either
  I'm not done sleeping
  I'm awake, but I want to sleep a bit more
  Let me sleep, but I need the lamp on
  We're having a lie-in today
  I was up late, so let me sleep
  Never mind, go back to sleep
  I'm so tired because Ada was up all night
  Would it be okay if I stayed in bed another twenty minutes?
  Give me another forty winks
  I can't face it yet
  Stay quiet until nine
  Let us sleep until the baby wakes
  Let me rest my head
  I want to go to sleep
  I'm going to sleep a bit more
  I want to doze a little
  I didn't get much sleep
  I haven't had any rest
  I'm not going to get up
  Do I have to get up? I'm tired
  Leave us alone
  Don't wake us
  Don't wake me again until nine
  Don't wake me again before nine
  Don't wake me again so early
  Don't wake me again now
  I refuse to get up before the sun does
  My head hurts leave me alone
  We don't have to be there till eleven let us sleep
  I'm shattered
  I'm dead tired
  I feel tired
  I'm feeling tired
  I'm barely awake
  I'm hardly awake
  I can't open my eyes
  I don't want to
  Don't make me
  I don't wanna get up
  I'm not gonna get up
  Do I need to get up?
  Must I get up?
  I must sleep
  Give me a break
  Give us a break
  Silence
  Leave me
  Keep snoozing
  Let me sleep until I have to get up
  I don't have to be up until eight
  I don't have to be up until eight today
  I don't need to be awake until half past eight
  I don't really have to be out of bed until nine
  I do not have to be up until eight
  I didn't have to be up until eight
  I shouldn't have to be up until eight
  I haven't got to be up until eight
  I needn't be up until eight
  I only have to be up at eight
  I only need to get up by half past eight
  Stop. I don't have to be up until eight.
  It's Wednesday, I don't have to be up until eight
  The alarm is wrong, I don't have to be up until eight
  I'll be up at eight
  I'll get up at the next one
  I'm getting up at half past eight
  I'll get up by eight
  I'm getting up by eight
  """

  # Also some minutes after the ring, when the person and Orac have spoken of something else. But "Ten minutes" can answer a question.
  @a_while """
  Five more minutes
  Ten minutes
  Ten more minutes, please
  Just five minutes
  Another ten minutes
  One more minute!
  A few more minutes
  A couple more minutes
  In ten minutes
  Give me ten minutes
  Give me another ten minutes
  Let me have five more minutes
  Can I have five more minutes?
  Could I get another ten minutes?
  May I have ten more minutes, please?
  I need five more minutes
  I want ten more minutes
  I'd like another five minutes
  Can you wake me again in ten minutes?
  Wake me in ten minutes
  Ring again in ten minutes
  Ask me again in ten minutes
  Remind me in ten minutes
  Remind me again in five minutes
  Come back in ten minutes
  I'll get up in ten minutes
  I'll be up in five minutes
  I'm not getting up for another ten minutes
  How about ten more minutes?
  How about half an hour later?
  What about five more minutes?
  Put it off for ten minutes
  Push it back ten minutes
  Move it ten minutes
  Make it ten minutes later
  Set it ten minutes later
  Set the alarm ten minutes later
  Move the alarm ten minutes
  Lamp off, five more minutes
  Lamp off and wake me in ten minutes
  Turn on the light I need five more minutes
  Warm up the bathroom, I'll get up in ten minutes
  Stop it! Five more minutes!
  Stop. Ten more minutes.
  No, in ten minutes
  No need to wake me again until nine
  No need to wake me again before nine
  I'd like you to wake me in ten minutes
  Tell Ada to wake me in ten minutes
  Another hour, please
  Give me another half an hour
  Not yet, ten minutes
  Did I sleep at all? Five more minutes, please
  Oh no, five minutes
  Orac, five more minutes
  Hey Orac, ten minutes
  Twenty five more minutes
  10 more minutes
  This is way too early
  It is much too early
  It's really early
  It's very early
  Ten more mins
  At least ten more minutes
  I would love another half an hour
  You said ten more minutes
  Come back after ten more minutes
  Don't ring for another ten minutes
  Is there enough time for ten more minutes?
  Lamp on but ten more minutes
  Ten extra minutes
  A quarter of an hour
  That can wait ten minutes
  Will you wait ten minutes?
  I really need ten minutes
  Turn off the lamp because it's too early
  It's too early
  It's so early
  Too early!
  Is there time for ten more minutes?
  Is there still time for five more minutes?
  Set the alarm for ten minutes
  Ugh five more minutes
  Hmm five more minutes
  Ten more minutes Mum
  Five or ten more minutes
  Ten minutes max
  No five more minutes
  Not yet five more minutes
  Not now ten more minutes
  I can't get up ten more minutes
  I'm not ready ten more minutes
  Can't you wait ten minutes?
  Have I got time for ten more minutes?
  Do I have time for another ten minutes?
  Mum, five more minutes
  Darling five more minutes
  Ada five more minutes
  Five more minutes Ada
  Oh come on, ten more minutes
  Oh come on ten more minutes
  It's too early for this
  It's still early
  Still early
  Isn't it too early?
  Stop ringing for ten minutes
  Turn it off for ten minutes
  Turn the alarm off for ten minutes
  Ten minute more
  Give me ten minute
  Set a ten minute alarm
  I'm awake but give me ten more minutes
  OK but in ten minutes
  Yes, in ten minutes
  Yeah yeah, five minutes
  OK OK, five more minutes
  Just this once, ten more minutes
  Ten more minutes and I'll get up
  I'll get up in half an hour
  Half an hour more
  An hour more
  One more hour
  Another half hour
  Come back in half an hour
  Try again in half an hour
  Call me again in ten minutes
  Can you come back in ten minutes?
  Could you ring again in a quarter of an hour?
  Hold off until Ada's out of the shower
  Put it off until quarter to eight, please
  Wait till quarter past
  Not until nine
  No alarm until nine
  Give me until nine
  Leave me until nine
  I have until half past eight
  I've still got until eight
  We've got till nine
  There's no need to get up until nine
  There's no need to get up this early
  Let it wait until nine
  Push it back until nine
  Extend it by five minutes
  Repeat in twenty five minutes
  Shift the alarm half an hour later
  Move the alarm on by ten minutes
  Gimme like twenty more minutes
  I'm allowed... ten more minutes
  Ten more minutes, love
  Mate, five more minutes
  Just a tiny bit, ten minutes
  I think I need ten more minutes
  I need five more minutes, but I'm awake
  Ten more minutes and I'm up
  I said five more minutes
  I dare you, ten more minutes
  Is there any chance of another ten minutes?
  Couple more minutes Ada
  Some more minutes, Ada
  Another few minutes
  A whole hour
  It's a little early
  It's a bit early
  Both of us need ten more minutes
  I'm tired, but I need ten more minutes
  It's the middle of the night
  Nobody gets up at this hour, leave it another 30 minutes
  Ten minutes would be lovely
  Ten more minutes would be nice
  Would a few extra minutes be possible?
  Would you mind waiting another ten minutes?
  It's far too early
  I should get another hour
  Shall we make it ten more minutes?
  I think ten more minutes would do
  Not before eight
  No getting up before eight today
  Blimey another ten minutes
  Another few minutes Ada
  Another half an hour Ada
  Another hour Ada
  A few more minutes Ada
  I don't want to get up for another hour
  Don't ring again for ten minutes
  I was up late so another hour please
  I need another hour, but I'm awake
  I need another hour this morning
  All right ten more minutes
  Stop the alarm for ten minutes
  Hold the alarm for a quarter of an hour
  Add ten minutes
  Let's say ten more minutes
  Perhaps in ten minutes
  Thirty seconds
  Ten more minutes is all I need
  Not this early
  That's too early
  It's too early in the morning
  Ten more minutes, for God's sake
  Ten more minutes if that's OK
  Mute it for ten minutes
  Mute the alarm for ten minutes
  Pause for ten minutes
  Silence the alarm for ten minutes
  Alarm off for ten minutes
  Turn off the alarm for ten minutes
  Set it back ten minutes
  Set the alarm back ten minutes
  Check back in ten minutes
  Ten more minutes before I get up
  Ten more minutes till I get up
  Ten more minutes before you wake me
  Give me an hour until I have to get up
  Wait ten minutes before you ring again
  Any chance of ten more minutes?
  """

  # Later in a conversation, these can be about anything.
  @put_off """
  In a minute
  I'm getting up in a minute
  Just a second
  Give me a sec
  A bit longer
  A little longer, please
  Just a little bit longer
  Later
  Later, please
  Not now, later
  Maybe later
  Wake me later
  Wake me up later
  Wake me again later
  Ring later
  Have it ring later
  Do it later
  Try again later
  Come back later
  Give me a moment
  Ten more
  Ten more, please
  Ten
  Another ten
  Give me ten
  Not yet
  Not yet, please
  In a bit
  In a while
  Soon
  A bit more
  Just a bit more
  Not now
  Wait
  One moment, please
  I'll do it later
  I'll get up soon
  Again in ten
  In ten
  Just ten
  Only ten
  Not yet. Later.
  I need more time
  Give me more time
  A little more time, please
  Come back in ten
  Try again in ten
  Wake me in ten
  Ring again in ten
  Ask me again in ten
  Ten please
  One more
  Hang on
  Hold on
  Come on, not yet
  Give me a few
  In a few
  Just a couple
  Postpone it
  Postpone the alarm
  Delay it
  Put it off
  Push it back
  Move the alarm back
  Shift it back a bit
  Nudge me again
  Call me back later
  Ring me back in ten
  I need ten
  I want ten
  I'd like to have ten
  Give us ten
  Get me ten
  I said ten
  Oh ten
  Ugh, ten
  Ugh ten
  Mm ten
  No ten
  OK ten
  Yes ten
  By ten
  Ten then
  Ten max
  Oh god, not yet
  No thanks, try me later
  Can we push this back by twenty?
  Could we have the alarm a bit later today?
  The bed is so warm I'm not leaving it yet
  A tiny bit longer
  Can't I stay here a bit longer?
  I'm staying put for a while
  Wake me again
  Ring again, please
  Try me again
  Remind us again
  Come back
  Don't ask me again yet
  My eyes won't open try again later
  Hopeless come back in a bit
  Babe give us another ten
  I can't move yet try me at half past
  Gimme ten
  Not quite yet
  Not right now
  Leave it for now
  I know, in a minute
  I heard you, in a minute
  Orac not yet
  I have to get up by eight
  """

  @for_a_timer """
  Set a timer for ten minutes
  Set a timer for ten minutes, please
  Set a timer, ten minutes
  Timer. Ten minutes.
  Start a ten minute timer
  Ten minute timer
  Timer for ten minutes
  Can you set a timer for the eggs, six minutes?
  Set an egg timer for six minutes
  I need a timer for ten minutes
  Add five minutes to the timer
  Make the timer five minutes longer
  Five more minutes on the timer
  How many minutes are left on the timer?
  Set a sleep timer
  Cancel the timer
  Give the pasta timer two more minutes
  Start a pasta timer for twelve minutes
  Set a timer, I'm not ready yet
  """

  @for_a_thing """
  Turn it up a bit
  A bit louder
  A bit warmer, please
  Turn on the lamp
  Lamp on
  Make it a bit brighter
  Turn on the bedside lamp
  Turn on the bed lamp
  Start the coffee machine
  Quieter
  Make it quieter
  Turn everything off
  Open the blinds a bit
  Skip this one
  Turn on the reading lamp for ten minutes
  Turn on the reading lamp, for ten minutes
  Turn the lamp off in ten minutes
  Leave the heater on for ten more minutes
  Keep the heater on a bit longer
  Leave it on a bit longer
  Let the heater run for ten minutes
  The heater, for ten more minutes
  Run the fan for twenty minutes
  I need the heater for ten minutes
  Dim the lights for ten minutes
  Close the blinds later
  Turn it up for a few minutes
  Turn it on for ten minutes
  Play some music for ten minutes
  Play the radio for ten minutes
  Skip ten minutes
  Go back five minutes
  Skip forward two minutes
  Stop the music
  Turn the TV off
  What's on TV later?
  Turn on the coffee machine in five minutes
  Turn on the coffee machine, I'll be down in five minutes
  Turn the lamp off, after ten minutes
  Go forward ten minutes
  Turn on the heater. In an hour.
  Pasta, heater, ten more minutes on low
  Give the pasta five more minutes
  Leave the heater on until nine
  Leave it on until nine
  Too quiet
  It's so quiet
  Ten more minutes for eggs
  """

  # They have a word for sleep, and nobody asks for more of it.
  @of_sleep """
  Put the TV to sleep
  Let the dog sleep
  The kids need some sleep
  Is Ada still asleep?
  How long did I sleep?
  Did I sleep well?
  How much sleep did I get?
  What is my sleep score?
  Start sleep mode
  Play sleep sounds
  Turn off the sleep sounds
  Do you ever sleep?
  I can't sleep any longer
  I can't sleep
  Turn it off, I can't sleep any longer
  I don't want to sleep any longer
  I didn't sleep well
  No more sleep
  That was a good sleep
  Alright, I'm off to bed.
  I'm going to bed
  I cannot sleep
  I couldn't sleep at all
  I won't sleep now
  I never sleep in the car
  I don't need any more sleep
  I don't even want to sleep
  I really don't need to sleep
  I don't want to sleep now
  I don't really need more sleep
  I'm not sleeping
  I never sleep
  When can I sleep again?
  Where can I sleep tonight?
  How long can I sleep?
  What time can I sleep until?
  Cancel my snooze for today
  Stop the snooze button
  When do you sleep?
  Where do you sleep?
  Who is asleep?
  Which one of you is asleep?
  Did you sleep?
  Does it sleep?
  Was I asleep?
  Were we asleep?
  Are you asleep?
  Have you had enough sleep?
  Don't let me sleep
  Don't let me sleep any longer
  You must not let me sleep any longer
  You shouldn't let me sleep any longer
  How can I get more sleep?
  When can I get some sleep?
  I don't want to go back to sleep
  I'm not going back to bed
  I'm not tired
  I'm no longer tired
  I don't need a nap
  I don't want a snooze
  I don't want to snooze
  I don't want to stay in bed
  I won't go back to bed
  Do you sleep?
  I've had enough sleep
  I'm tired of waiting
  The rest can wait
  The rest of us too
  Stay in bed, love
  Snooze is for others
  Snooze was yesterday
  I'd love to stay in bed, but I have to go
  I'm tired, but I have to get up
  It's too early, but I'm up
  I want to sleep, but the bus leaves
  I'm tired, but my bus leaves
  I slept well
  Let me sleep in tomorrow
  I need more sleep tonight
  I'd like to sleep longer on Sunday
  I'd like to sleep longer on the weekend
  I was so tired last night
  Turn on the sleep music
  What's my sleep score today?
  I'll sleep on the bus
  Sleep in the car, Ada
  I want to sleep longer next weekend
  I won't go back to sleep
  I never sleep in
  No more sleep for me
  No snooze today
  I'm awake, just a bit tired
  I'm getting up, give me a moment
  We're up, just a second
  I'm wide awake, hold on
  I'll get up, hang on
  I have to get up, I'm so tired
  I need to get up, wait
  I want to get up, wait
  I don't need ten minutes
  I don't want an hour
  I don't need any more
  It's lovely in bed, but I have to go
  I want to sleep longer tonight
  I was up a while last night
  Where do I sleep?
  What is another hour?
  When is my nap?
  Did I sleep in?
  Does it ring again later?
  Has it done that yet?
  Have I done that yet?
  Are they asleep?
  Was it too early?
  Was the alarm too early?
  I'm up, it's very early
  """

  @something_else """
  I'm awake
  I'm up
  I'm up now, thanks
  Thanks
  Thank you
  No
  Yes
  OK
  Never mind
  Another one
  Tell me more
  Another joke, please
  One more joke
  See you soon
  I'll be there soon
  Remind me in ten minutes to feed the cat
  What time is it in twenty minutes?
  At seven
  Half past seven
  Quarter to seven
  Seven o'clock
  Good morning, what's the weather like?
  Is it still dark outside?
  It's cold
  What day is it today?
  Add more milk to the list
  Play something quiet
  What's on today?
  Tell me when an hour is over
  Set an alarm for tomorrow
  Read me the rest of the news
  How's the traffic?
  How many minutes does an egg take?
  What time is it in ten minutes?
  Is it going to rain later?
  Will it rain later?
  What's the weather like later?
  When does the bus leave, in ten minutes?
  I have to leave in ten minutes
  My bus goes in ten minutes
  I have a meeting in thirty minutes
  It takes twenty minutes
  The eggs need six minutes
  I'll call Ada later
  Remind me later to call Ada
  Remind me in ten minutes to take my pills
  Put milk on the list, I'll go shopping later
  See you later
  Talk to you later
  Good morning
  Read me the news for five minutes
  Breakfast in ten minutes
  Tell Ada that breakfast is in ten minutes
  I'll be home later
  Coffee in five minutes, please
  Order the taxi for ten minutes from now
  Is it time yet?
  What's the time?
  Is there time for a coffee?
  Will it rain later today?
  Do I need an umbrella later?
  Good morning, what's the weather later?
  Remind me to call the school in ten minutes
  Wait, what time is it?
  Wait a minute, what day is it?
  Just a second, is it Monday?
  Hold on, what's the weather?
  Hang on, is the heater on?
  One moment, I need the lamp
  Wait, turn on the lamp
  Wait, I'm up
  One second, I'm awake
  I can't wait
  Don't wait for me
  Not yet, I'm up
  Shut up, I'm already up
  It's too early, but I'm awake now
  I'm wide awake
  I'm getting up
  I'm getting up now
  I'm up by now
  I'll get up now
  I have to get up
  I need to get up
  I want to get up
  Later, I'm off
  No more
  No longer
  Not any more
  Not any longer
  The later one
  The longer one
  That's more like it
  Later today
  I don't need ten more minutes
  I don't want any more time
  I don't need any longer
  I won't need another hour
  Don't give me ten more minutes
  Don't wake me again
  Don't ring again
  Don't come back
  Don't try again later
  No need to ring again
  Don't ask me again
  Don't remind me again
  Don't bother me again
  Never wake me again
  No need to wake me again
  There's no need to wake me again
  You don't need to wake me again
  You don't have to wake me again
  You needn't wake me again
  You must not wake me again
  I don't need you to wake me again
  You won't need to wake me again today
  No need to come back
  No need to try again
  It's ten minutes to seven
  It's ten minutes past seven
  Ten minutes after seven
  Two hours before that
  Ten minutes earlier
  Ten minutes till the bus
  I'm going in ten minutes
  I have to go in ten minutes
  I'll be back in ten minutes
  We leave in half an hour
  What's on in ten minutes?
  Has it been ten minutes?
  Have you got ten minutes?
  Do you have ten minutes?
  Does it take ten minutes?
  Did it ring again?
  Who rings again in ten minutes?
  Are you quiet?
  No alarm until Monday
  It's five minutes past seven
  Wake me ten minutes before eight
  Wake me ten minutes earlier
  Ten more minutes until I have to leave
  Any chance of rain later?
  Wake me at 7:30
  Turn it off in ten minutes
  One minute, what time is it?
  How much longer until the coffee is ready?
  When is my snooze over?
  Did I snooze yesterday?
  I don't have to get up today
  I don't have to be up, but I'm awake anyway
  I don't have to be up until eight tomorrow
  I don't have to call Ada until eight
  I have to be up before eight
  I'm up at last
  I'll be up all day
  I'll be home by eight
  I'm getting up at eight tomorrow
  I'm at work until eight
  I have a meeting until eight
  We have got until Friday to pay
  There's nobody here until eight
  What time do I have to be up?
  Ada gets up at eight
  """

  # The message before, what Orac says to it, and what the person answers.
  @about_something_else """
  Set an alarm for tomorrow. | At what time? | Ten.
  Set a timer. | For how long? | Ten minutes.
  Set a timer for ten minutes. | Timer set for ten minutes. | Make it fifteen minutes.
  Set a sleep timer. | For how long? | Half an hour.
  Which timers run? | The one for the pasta runs. | Ten more minutes.
  Wake me tomorrow. | When? | In an hour, no, at ten
  Turn on the heater. | For how long? | Another hour.
  Add eggs to the list. | How many? | Ten, please.
  Add milk to the list. | How much? | A bit more.
  I need a taxi. | How soon? | In ten minutes.
  Tell Ada that I'm late. | How late are you? | Ten minutes.
  Wake Ada on Friday. | How early should she get up? | Ten.
  Remind me to drink some water. | How often? | Ten minutes.
  Start the dishwasher. | Now, or later? | Later.
  Play the radio. | Shall I turn it off after a while? | In half an hour.
  Turn off the fan. | In how many minutes? | Ten.
  Turn off the fan. | Is that for the minutes that you said? | Ten.
  Turn off the fan. | In a minute? | In ten minutes.
  Turn off the fan. | Is that two hours from now? | In half an hour.
  Turn off the fan. | In an hour? | In half an hour.
  Move my alarm. | Which alarm? | Ten.
  Move them. | Both alarms? | Ten.
  I have a meeting. | Shall I remind you of it? | In ten minutes.
  Good morning. | Shall I wake Ada? | In ten minutes.
  Cancel the alarm. | Which one: eight, or ten? | Ten.
  I have to go to town. | Tell me when you leave. | In ten minutes.
  I'm so tired. | At what time shall I wake you again tomorrow? | Ten.
  The eggs are on. | Egg timer set for six minutes. | Ten more minutes.
  """

  @about_the_light """
  Good morning. | Shall I turn on the lamp? | Not yet.
  Make it brighter. | How bright? | A bit more.
  Turn it down. | Which one do you mean? | Wait.
  """

  @about_the_ring """
  Ten more | Ten more of what? | Ten.
  I need a bit longer | How much longer? | Ten.
  My head hurts. | Do you want to sleep a little longer? | Ten.
  My head hurts. | Are you tired? | Ten more.
  My head hurts. | Are you still in bed? | Ten more.
  My head hurts. | Shall I leave you in peace? | Not yet, later.
  My head hurts. | Do you need more time? | Ten.
  My head hurts. | Shall I ring again? | In ten.
  My head hurts. | It rings again in nine minutes. | Ten.
  My head hurts. | Shall I wake you again at ten? | Later.
  My head hurts. | Shall I come back again? | In ten.
  My head hurts. | Do you need ten more minutes? | Not yet.
  My head hurts. | Would you like another half an hour? | Just ten.
  My head hurts. | Shall I give you ten more minutes? | Only ten.
  My head hurts. | Should I give you half an hour longer? | Just ten.
  My head hurts. | Can I give you ten more minutes? | Just ten.
  My head hurts. | The lamp is on. | Ten more.
  Good morning. | Alarm set for ten tomorrow. | Ten more.
  Orac? | Yes? | Ten more.
  Orac? | Hello, what is it? | Ten more.
  Orac? | Good morning, how can I help you today? | Ten more.
  Orac? | What can I do for you? | Later.
  Orac? | How are you? | Not yet.
  Orac? | What's that? | Ten more.
  Snows. | Sorry, what was that? | Ten more.
  Snows. | Pardon me? | Ten more.
  Snows. | What did you say? | Ten more.
  Snows. | Can you say that again, please? | Ten more.
  Snows. | Can you repeat what you said? | Ten more.
  Snows. | What do you need? | Ten more.
  Snows. | What would you like? | Ten more.
  Thanks. | Do you want anything else? | Ten more.
  """

  describe "a wish for more sleep" do
    test "success: a word for sleep counts in each place of a conversation" do
      for text <- lines(@sleep),
          place <- [:first, :later, :answer],
          do: assert({text, place, wish(text, place)} == {text, place, :snooze})
    end

    test "success: a noise or a name beside it changes nothing" do
      for word <-
            ~w(no nope nah yes yeah ok okay oh um uh ugh hmm mm ah god hey well sorry please thanks) ++
              ~w(mum mummy dad daddy darling mate),
          do: assert({word, AfterARing.wish(word <> " not yet")} == {word, :snooze})
    end

    test "invariant: one for another day is none" do
      for day <- ~w(Monday Tuesday Wednesday Thursday Friday Saturday Sunday weekend),
          text <- ["Let me sleep longer on the #{day}", "Let me sleep until #{day}"],
          do: assert({text, wish(text)} == {text, nil})
    end

    # Each speech-to-text writes these in its own way.
    test "invariant: the short form and the long form of the same words are one wish" do
      for {wish, pairs} <- [
            snooze: [
              {"I'll get up at eight.", "I will get up at eight."},
              {"We'll get up at half past eight", "We will get up at half past eight"},
              {"We're getting up at eight", "We are getting up at eight"},
              {"We're tired", "We are tired"},
              {"We aren't awake yet", "We are not awake yet"},
              {"We'd like to sleep longer", "We would like to sleep longer"},
              {"I can't keep my eyes open", "I can not keep my eyes open"},
              {"I shouldn't get up yet", "I should not get up yet"},
              {"I shouldn't have to be up until eight", "I should not have to be up until eight"},
              {"I needn't be up until eight", "I need not be up until eight"},
              {"I wouldn't mind ten more minutes", "I would not mind ten more minutes"},
              {"That isn't enough sleep", "That is not enough sleep"},
              {"That wasn't enough sleep", "That was not enough sleep"},
              {"It'll wait ten minutes", "It will wait ten minutes"},
              {"There's no need to get up until nine", "There is no need to get up until nine"},
              {"Lamp off let's sleep a bit longer", "Lamp off let us sleep a bit longer"},
              {"Lamp off I'll get up in ten minutes", "Lamp off I will get up in ten minutes"}
            ],
            none: [
              {"I'll get up, hang on", "I will get up, hang on"},
              {"I won't need another hour", "I will not need another hour"},
              {"I shouldn't sleep any longer", "I should not sleep any longer"},
              {"We're up, just a second", "We are up, just a second"}
            ]
          ],
          {short, long} <- pairs,
          text <- [short, long] do
        assert {text, AfterARing.wish(text) || :none} == {text, wish}
      end
    end

    test "success: so do some more minutes, but not as an answer to a question about something else" do
      for text <- lines(@a_while),
          {place, wish} <- [first: :snooze, later: :snooze, answer: nil],
          do: assert({text, place, wish(text, place)} == {text, place, wish})
    end

    # A speech-to-text can leave out each mark.
    test "success: it counts beside other words, with no mark between them" do
      for before <- ["please", "oh no", "um", "uh", "well", "yes", "yep", "OK", "okay", "sorry"],
          do:
            assert({before, AfterARing.wish(before <> " ten more minutes")} == {before, :snooze})

      for behind <- ["please", "thanks", "then", "now"],
          do:
            assert({behind, AfterARing.wish("ten more minutes " <> behind)} == {behind, :snooze})

      for wish <- [
            "I need a little more sleep",
            "I want to sleep a bit longer",
            "I just need ten minutes",
            "I get up in ten minutes",
            "I would like to sleep longer",
            "I could sleep for another hour",
            "I'd like ten more minutes",
            "I'm so tired",
            "I'll get up in ten minutes",
            "let me sleep",
            "give me five more minutes",
            "wake me in ten minutes"
          ],
          do: assert({wish, AfterARing.wish("lamp off " <> wish)} == {wish, :snooze})
    end

    test "success: right after the ring, a sleepy person can say less" do
      for text <- lines(@put_off),
          {place, wish} <- [first: :snooze, later: nil, answer: nil],
          do: assert({text, place, wish(text, place)} == {text, place, wish})
    end

    test "invariant: an order for a timer is none" do
      for text <- lines(@for_a_timer), do: assert({text, wish(text)} == {text, nil})
    end

    test "success: beside a timer, only a word for sleep is one" do
      for text <- [
            "Set a snooze timer for ten minutes",
            "Set a timer for ten minutes, I need more sleep"
          ],
          do: assert({text, wish(text)} == {text, :snooze})
    end

    test "invariant: an order for a lamp, a heater or a player is none, also one with minutes" do
      for text <- lines(@for_a_thing), do: assert({text, wish(text)} == {text, nil})
    end

    test "invariant: a question about sleep, and somebody who cannot sleep, ask for none" do
      for text <- lines(@of_sleep), do: assert({text, wish(text)} == {text, nil})
    end

    test "invariant: other words are none, also with \"later\" or with minutes" do
      for text <- lines(@something_else), do: assert({text, wish(text)} == {text, nil})
    end
  end

  describe "a wish to be left alone" do
    test "success: these words ask for nothing else" do
      for text <- [
            "Make it quiet here.",
            "Be quiet for a while, please",
            "Oh, leave me alone!",
            "Go away. Leave me in peace.",
            "Don't wake me",
            "Give me a break",
            "Hush",
            "Shut up!",
            "Turn off the TV and be quiet"
          ],
          do: assert({text, in_each_form(text, &AfterARing.alone?/1)} == {text, true})
    end

    test "invariant: beside another word for more sleep, and with no such words, there is none" do
      for text <- [
            "Leave me alone, five more minutes",
            "Shut up, one more minute",
            "Go away, I'm tired",
            "Leave me alone. Not yet.",
            "Let me sleep",
            "Snooze",
            "It's too quiet here",
            "Turn off the TV"
          ],
          do: assert({text, in_each_form(text, &AfterARing.alone?/1)} == {text, false})
    end

    test "success: beside it, only a wish for more sleep is a plain one" do
      for {text, plain?} <- [
            {"Ten more minutes", true},
            {"Leave me alone, five more minutes", true},
            {"I'm so tired", true},
            {"Leave me alone", false},
            {"Pass me the towel", false},
            {"Turn off the alarm", false}
          ],
          do: assert({text, AfterARing.plain?(text, :first)} == {text, plain?})
    end
  end

  describe "until when somebody wants to sleep" do
    @ten [~T[10:00:00], ~T[22:00:00]]

    test "success: it is each time of the day that they can mean" do
      for {text, times} <- [
            {"I don't have to be up until ten", @ten},
            {"I don't have to be up until ten today", @ten},
            {"I only have to be up at ten", @ten},
            {"I'll get up by ten", @ten},
            {"Let me sleep until about ten, please", @ten},
            {"I can sleep until ten", @ten},
            {"I've got until ten", @ten},
            {"Give me until ten", @ten},
            {"There's no need to get up before ten", @ten},
            {"Don't wake me again until ten", @ten},
            {"Wake me again at ten", @ten},
            {"My shift starts at eleven, so let me sleep until ten", @ten},
            {"I went to bed at two, let me sleep until ten", @ten},
            {"I'm going back to bed until ten", @ten},
            {"I'm going to sleep until ten", @ten},
            {"I'm going back to sleep, I don't have to be up until ten", @ten},
            {"Let me sleep! I don't have to be up until ten.", @ten},
            {"I'll get up at half nine", [~T[09:30:00], ~T[21:30:00]]},
            {"Put it off until quarter to eight, please", [~T[07:45:00], ~T[19:45:00]]},
            {"Let me sleep until noon", [~T[12:00:00]]},
            {"Let me sleep until ten tonight", [~T[22:00:00]]},
            {"I don't have to be up until ten in the morning", [~T[10:00:00]]},
            {"It's too early in the morning, let me sleep until ten", @ten},
            {"It's only nine, I don't have to be up until ten", @ten},
            {"I didn't sleep well, let me sleep until ten", @ten},
            {"Ten more minutes, I don't have to be up until eleven",
             [~T[11:00:00], ~T[23:00:00]]},
            {"Turn off the alarm, I don't have to be up until ten", @ten},
            {"I don't have to be up until ten, so wake me at ten", @ten},
            {"I don't have to be up until ten, so set an alarm for ten", @ten}
          ],
          do: in_each_form(text, &assert({&1, AfterARing.until(&1, :first, [])} == {&1, times}))
    end

    test "invariant: words that do not say one such time have none" do
      for text <- [
            "Snooze",
            "Ten",
            "Ten more minutes",
            "I'll get up in ten minutes",
            "Let me sleep until Ada is up",
            "Let me sleep until nine or ten",
            "Let me sleep until nine, I don't have to be up until ten",
            "Wake me at ten",
            "Leave the heater on until ten",
            # These say when it is not.
            "I don't have to be up at seven today",
            "I can't get up at seven",
            "I'm not getting up by seven"
          ],
          do: assert({text, AfterARing.until(text, :first, [])} == {text, []})
    end

    # Who goes to bed at nine in the evening can also have heard a ring just before, eg for a pill.
    test "invariant: neither have those of somebody who means the next morning" do
      for text <- [
            "Good night. I don't have to be up until ten.",
            "Goodnight, let me sleep until ten",
            "I'm off to bed, let me sleep until ten",
            "I'm going to sleep now, I don't have to be up until ten",
            "I'll call it a night, I don't have to be up until ten",
            "Night! I don't have to be up until ten.",
            "I'm done for the night, I don't have to be up until ten",
            "Nighty night! I don't have to be up until ten.",
            "Sleep well! I don't have to be up until ten.",
            "It's bedtime, I don't have to be up until ten",
            "Time for bed. I don't have to be up until ten.",
            "See you in the morning. I don't have to be up until ten.",
            "I don't have to be up until ten tomorrow",
            "I have to work tomorrow, but I don't have to be up until ten",
            "Set an alarm for tomorrow, I don't have to be up until ten",
            "Cancel my alarm for seven, I don't have to be up until ten",
            "Cancel all my alarms, I don't have to be up until ten",
            "The seven o'clock alarm can go, I don't have to be up until ten",
            "Wake Ada at seven, I don't have to be up until ten"
          ],
          do: assert({text, AfterARing.until(text, :first, [])} == {text, []})
    end

    # For an alarm that is missing, it does not matter on which day it has to ring.
    test "success: the next morning counts too for what has to ring in the end" do
      for text <- [
            "I don't have to be up until ten",
            "Good night. I don't have to be up until ten.",
            "Wake Ada at seven, I don't have to be up until ten",
            "Wake Ada at seven, let me sleep until ten",
            "I don't have to be up until ten, but wake Ada at seven",
            "Let me sleep until ten, and wake Ada at seven"
          ],
          do: assert({text, AfterARing.sleeps_until(text, true)} == {text, @ten})
    end

    test "success: with no ring before it, that can be on each day" do
      for text <- [
            "I don't have to be up until ten, but wake Ada at seven",
            "I don't have to be up until ten tomorrow, but wake Ada at seven",
            "Wake Ada at seven, I don't have to be up until ten on Saturday"
          ],
          do: assert({text, AfterARing.sleeps_until(text, false)} == {text, @ten})
    end

    test "invariant: with no such time, or right after a ring with another day, there is none" do
      for text <- [
            "Wake Ada at seven",
            "Wake Ada at seven, I'm so tired",
            "I don't have to be up at seven today",
            "I don't have to be up until ten tomorrow",
            "I don't have to be up until ten on Saturday"
          ],
          do: assert({text, AfterARing.sleeps_until(text, true)} == {text, []})
    end

    # The first ones are words of a person, and the others are words of Orac.
    test "invariant: neither have those that come behind words on another day" do
      for before <- [
            "Cancel my alarm for tomorrow.",
            "Cancel my alarms for the weekend.",
            "Cancel all my alarms.",
            "What's tomorrow's weather like?",
            "Wake Ada at seven in the morning.",
            "Time for bed!",
            "Alarm for seven tomorrow morning cancelled.",
            "The one for nine on Saturday morning is still set.",
            "No alarms are set.",
            "Good night, sleep well!"
          ] do
        until = AfterARing.until("I don't have to be up until ten", :first, [before, "Snooze."])
        assert {before, until} == {before, []}
      end
    end

    test "success: words on the same day change nothing" do
      for before <- [
            "Good morning!",
            "How cold is it this morning?",
            "Alarm set for nine this evening.",
            "It rings again in nine minutes."
          ] do
        until = AfterARing.until("I don't have to be up until ten", :first, [before])
        assert {before, until} == {before, @ten}
      end
    end

    test "invariant: later in a conversation, a time can be for something else" do
      for place <- [:later, :answer],
          do: assert(AfterARing.until("I don't have to be up until ten", place, []) == [])
    end
  end

  describe "the minutes in words that are no order" do
    test "success: fewer than the usual ones count, in the part that asks for more sleep" do
      for {text, minutes} <- [
            {"Shut up, one more minute", 1},
            {"Go away! Five more minutes!", 5},
            {"Get lost, just give me three minutes", 3},
            {"Turn on the lamp for an hour, I need five more minutes", 5}
          ],
          do: assert({text, minutes(text)} == {text, minutes})
    end

    # A ring too early harms nobody.
    test "invariant: more of them do not, and neither do those of something else" do
      for text <- [
            "Shut up, and let me sleep for ten more minutes",
            "I have two hours",
            "Turn on the lamp for two minutes, and let me sleep",
            "Set a timer for three minutes, and let me sleep",
            "Let me sleep",
            "Shut up"
          ],
          do: assert({text, minutes(text)} == {text, :usual})
    end
  end

  describe "what Orac has said just before" do
    test "success: after a question for a time, a length or a number, that is what they say" do
      for {said, heard, answer} <- talks(@about_something_else) do
        assert {heard, AfterARing.place(heard, ["Good morning", said])} == {heard, :answer}
        assert {heard, AfterARing.wish(answer, :answer)} == {heard, nil}
      end
    end

    test "success: after another question, a \"not yet\" is for that one" do
      for {said, heard, answer} <- talks(@about_the_light) do
        assert {heard, AfterARing.place(heard, [said])} == {heard, :later}
        assert {heard, AfterARing.wish(answer, :later)} == {heard, nil}
      end
    end

    test "success: a wish for more sleep counts after a question about the ring, one about nothing yet, and with no question" do
      for {said, heard, answer} <- talks(@about_the_ring) do
        assert {heard, AfterARing.place(heard, [said])} == {heard, :first}
        assert {heard, AfterARing.wish(answer, :first)} == {heard, :snooze}
      end
    end

    test "success: with nothing before them, their words are the first ones" do
      assert AfterARing.place(nil, []) == :first
      assert AfterARing.place("How can I help?", []) == :first
    end
  end

  describe "a stop" do
    test "success: it counts when they say nothing else" do
      for text <- [
            "Stop.",
            "Oh, stop it, please",
            "Stop that",
            "Stop the alarm",
            "Stop my alarm",
            "Alright, stop.",
            "Hey Orac, stop.",
            "Cancel",
            "Cancel it",
            "Cancel that",
            "Cancel the alarm",
            "Cancel my alarm",
            "Cancel the snooze",
            "No snooze",
            "No more alarm, please",
            "Alarm off",
            "Turn it off. Thank you",
            "Turn the alarm off",
            "Turn off the alarm",
            "Switch it off",
            "Switch the alarm off",
            "Switch off the alarm",
            "Turn off my alarm",
            "Oh stop it, turn my alarm off",
            "Turn that alarm off, please"
          ],
          do: assert({text, wish(text)} == {text, :stop})
    end

    # Else the second ring does not come, and the person oversleeps.
    test "invariant: a stop of something else is none for the alarm" do
      for text <- [
            "Stop the music",
            "Turn off my alarm for tomorrow",
            "Turn the TV off",
            "Cancel the timer",
            "Turn it off, I can't sleep any longer",
            "Good morning",
            ""
          ],
          do: assert({text, likely(text)} == {text, nil})
    end
  end

  # Claude has understood then that it is about the alarm.
  test "success: where Claude would end the alarm, each word counts that can mean more sleep" do
    for text <- [
          "Breakfast can wait ten minutes",
          "The tea needs a minute",
          "The dog can come in later",
          "The post can wait a little longer",
          "Let the dog sleep",
          "The snooze was a great idea"
        ] do
      assert {text, wish(text)} == {text, nil}
      assert {text, likely(text)} == {text, :snooze}
    end
  end

  describe "words that mean nothing to Claude" do
    # Else they sleep on, and nothing rings.
    test "success: up to three of them are a wish for more sleep" do
      for {text, wish} <- [
            {"Smooth.", :snooze},
            {"The snows, please", :snooze},
            {"Stop it", :stop},
            {"Five more minutes", :snooze}
          ],
          place <- [:first, :later, :answer],
          do: assert({text, place, AfterARing.perhaps(text, place)} == {text, place, wish})
    end

    test "success: as the first words after the ring, any sentence is one" do
      for text <- [
            "I'd rather miss the bus than get up now.",
            "The sun is down."
          ],
          {place, wish} <- [first: :snooze, later: nil, answer: nil],
          do: assert({text, place, AfterARing.perhaps(text, place)} == {text, place, wish})
    end

    test "invariant: words that want nothing, and words to somebody else, are none" do
      for text <- [
            "Never mind.",
            "No, thanks",
            "Thank you, Orac",
            "Thank you, Orak",
            "Cheers.",
            "Thank you very much",
            "Radio off",
            "Can you pass me the towel?",
            "I'm not tired",
            "I don't need a nap",
            "I'm awake, and the coffee is on",
            ""
          ],
          place <- [:first, :later, :answer],
          do: assert({text, place, AfterARing.perhaps(text, place)} == {text, place, nil})
    end
  end

  # Each of them reads a sentence in all its forms.
  defp wish(text, place \\ :first), do: in_each_form(text, &AfterARing.wish(&1, place))
  defp likely(text), do: in_each_form(text, &AfterARing.likely/1)
  defp minutes(text), do: in_each_form(text, &AfterARing.minutes/1)

  defp lines(text), do: String.split(text, "\n", trim: true)

  defp talks(text) do
    for line <- lines(text),
        [said, heard, answer] = String.split(line, " | "),
        do: {said, heard, answer}
  end
end
