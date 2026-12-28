# See a camera in Orac

Only [Orac's app for the iPhone and the iPad](../native/apple/Orac/README.md) shows the picture of a camera. The app is not in the App Store yet. In a browser, and in the app on a Mac, everybody at home sees only the name of the camera. Claude, Siri, and your voice devices do not know that you have a camera. So far, only one kind of camera has been tested.

## Add the camera

1. Add the camera to Home Assistant, and give it the area of its room. Check that its picture comes there.
2. Open Orac as an administrator of Home Assistant. With Home Assistant OS, open it in the sidebar. Push `Rooms`, then the cog at the top right, and then `Files`.
3. Push `New camera` below the name of the room, and then `Save`. You can change the name of the camera before you save.

If the camera has a lamp, a speaker, or a plug of its own, Orac puts it into the room by itself. Everybody at home can use it.

## Trust your phone

A camera opens only on a phone or a tablet that an administrator has trusted.

1. With Home Assistant OS, let phones and tablets in, as [the help of the app](../packaging/app/DOCS.md#phones-and-tablets) says.
2. Open Orac as an administrator of Home Assistant, best on a computer. With Home Assistant OS, open it in the sidebar. Push `Rooms`, then the cog at the top right, and then `Trusted phones`. This row is there only if Orac has a camera.
3. Write a name for the phone, eg "Anna's iPhone", and push `Trust a phone`. Orac shows a QR code, which works once, for ten minutes.
4. Scan the code with the camera of the phone, and push the link. Orac's app opens. Push `Trust`. If the phone asks whether Orac may use Face ID, say yes.

If you do this on the phone itself, push `This phone` or `This tablet` in place of scanning the code.

If the phone says `No usable data found` when you scan, it does not have Orac's app, or the app is too old.

If a phone is lost or has a new owner, push `Remove` beside its name, and then `Yes, remove it`. The phone then cannot open a camera any more.

## Look at the picture

In the app, open `Devices` in the room of the camera, and push the camera. The phone asks for Face ID, Touch ID, or your passcode. Then the picture comes.

Orac records nothing, and there is no sound. The picture ends when you go back, when you open another app, and when the phone locks.

If no picture comes, the app says why:

- `Not answering.` The camera or Home Assistant does not answer. Check the camera in Home Assistant.
- `No picture.` The camera has answered, but no picture reaches this phone. The cause can be a guest network, or the privacy mode of the camera.
- `This iPhone is not trusted.` An administrator has not trusted it yet, or has removed it.

After `Not answering.` and `No picture.`, the app tries again by itself. Keep the page open.

If the picture is not sharp, open the page of the camera in Home Assistant. Look among its disabled entities, and turn on `Enabled` for the sharp one. Then write its entity ID into the line `entity` of [the camera's file](files.md#a-camera).
