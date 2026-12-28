# The pictures for the App Store

They show the app with the made-up house. They have no real home, no name of a person, and no picture of a camera.

| Picture                      | What it shows                                                                                       |
| ---------------------------- | --------------------------------------------------------------------------------------------------- |
| `iphone-1.png`, `ipad-1.png` | The remote of the living room, with the TV on                                                       |
| `iphone-2.png`, `ipad-2.png` | The rooms                                                                                           |
| `iphone-3.png`, `ipad-3.png` | The lights and the devices of the living room                                                       |
| `iphone-4.png`, `ipad-4.png` | A question about the weather in the chat. Claude wrote the answer, and the weather there is made up |

On Orac's page in the App Store, they are in this order. The simulator of an iPhone 17 gives 1206 x 2622 pixels. The simulator of an iPad Pro 13-inch gives 2064 x 2752. Apple takes both sizes.

## Make them again

You need a Mac with Xcode, and [the app](../../native/apple/Orac/README.md) in the simulator.

1. Put `#made-up { display: none; }` at the end of `assets/css/app.css`. This hides the yellow line of the made-up house. Remove the words after the last picture.
2. Start the made-up house with `REAL_CLAUDE=1 mix phx.server`, and with a key for Claude in `ORAC_CLAUDE_KEY`. Only the picture of the chat needs this. It costs a few cents.
3. Before the app starts for the first time, take the microphone away from it, because a simulator hears the room around your Mac: `xcrun simctl privacy booted revoke microphone com.geodica.orac`.
4. On the iPad, open `Settings`, `Multitasking & Gestures`, and choose `Full-Screen Apps`. If not, the picture has a handle for the window in its corner.
5. Set the line at the top: `xcrun simctl status_bar booted override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState discharging --batteryLevel 100`. For the iPhone, add `--cellularMode active --cellularBars 4 --operatorName ''`.
6. Open the app from the Home Screen, and write `localhost:4640` as the address. Push `Watch TV` in the living room, and turn `Reading Lamp` and `Christmas Tree` on.
7. Take each picture with `xcrun simctl io booted screenshot iphone-1.png`. If both simulators are on, write the name of the device in place of `booted`.
8. Open each picture in `Preview`, push `File` and `Export`, and remove the tick at `Alpha`. Apple takes no picture with an alpha channel.
