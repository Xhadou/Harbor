# Trying Harbor on a real PC

Harbor for Windows was built without a PC at hand. It has been tested on a rented Windows machine
that has no graphics card, so nobody has yet watched a film with it on real hardware. That is what
you are here for. It takes about half an hour, plus an update at the end if there is one.

You need Windows 11, or Windows 10 22H2, on a 64-bit Intel or AMD PC, your own Harbor account, and
a film you can play, best of all one in 4K.

## Before you start

Write down:

- Windows version (press Win+R, type `winver`)
- Graphics card (Task Manager, Performance, GPU)
- Each screen's size, scale (Settings, System, Display) and whether HDR is on

## Install

1. Open the installer you were sent. Windows says "Windows protected your PC", because the app has
   no paid certificate. Choose **More info**, then **Run anyway**. Only do this with a file that
   came from us.
2. It installs for you alone and asks for no administrator password.
3. Start **Harbor** from the Start menu and sign in.

If you already use another app called Harbor, keep it. Check afterwards that it still opens and
still has your things.

## What to try

Mark each one: fine, odd, or broken. "Odd" counts: a flash, a stutter, something one pixel off.

**Playing**

| Try                                                            | It should                                                                                    |
| -------------------------------------------------------------- | -------------------------------------------------------------------------------------------- |
| Play a film, press `I`                                         | List "HW decode" with a name such as `d3d11va`. If the line is missing or says `no`, tell us |
| Leave a 4K film on for five minutes, press `I` again           | Play smoothly, with "Dropped" hardly growing                                                 |
| Play an HDR film, with HDR on in Windows if your screen has it | Show natural colours, not grey or glaring                                                    |
| Skip about, change the subtitles and the sound track           | Follow at once, sound and picture together                                                   |
| Press the play and pause key on your keyboard                  | Pause and go on                                                                              |

**The window, while a film plays**

| Try                                                         | It should                                                     |
| ----------------------------------------------------------- | ------------------------------------------------------------- |
| Drag an edge, maximise, restore, minimise and bring it back | Keep the picture filling the window, with the controls on top |
| Press `F` for full screen, then again                       | Cover the taskbar, then return to the same size and place     |
| Press `U` for the small window, then again                  | Stay on top of other windows, then return                     |
| Rest the pointer on the maximise button                     | Show Windows' choice of layouts (Windows 11)                  |
| Set the display scale to 125% or 150%                       | Stay sharp, with picture and controls lined up                |
| Drag the window to a second screen, best with another scale | Do the same there                                             |
| Close Harbor on that second screen, start it three times    | Open there each time, in the same size                        |

**Interruptions, while a film plays**

| Try                                        | It should                       |
| ------------------------------------------ | ------------------------------- |
| Lock the PC (Win+L), wait a minute, unlock | Show the picture again          |
| Put the PC to sleep mid-film, wake it      | Show the picture again          |
| Leave it playing and don't touch anything  | Never let the screen go dark    |
| Pause it and don't touch anything          | Let the screen go dark as usual |

**The rest**

| Try                                                  | It should                                         |
| ---------------------------------------------------- | ------------------------------------------------- |
| Walk through Home, Discover, Library and Settings    | Feel quick, scroll smoothly, with sharp text      |
| Change a setting, then look on your Mac or TV        | Show the same there                               |
| Close Harbor in the middle of a film, start it again | Offer to go on where you were                     |
| Uninstall it, when you are done                      | Leave nothing in the Start menu or on the desktop |

If you were sent two versions, install the older one first and let Harbor update itself. You should
still be signed in afterwards.

## When something goes wrong

Do this straight away, because playing something else starts the log again:

1. Take a screenshot (Win+Shift+S). For flicker or stutter, a short phone video is better.
2. In Harbor, open Settings, search for **Player log** and press **Export log**. The file
   `harbor-mpv-log.txt` is now in your Downloads.
3. If Harbor doesn't start any more, take the file `harbor-mpv.log` from the folder that opens when
   you press Win+R and enter `%APPDATA%\app.harbor.windows`. Take only that file: the others there
   can hold your sign-ins.
4. Send the picture and the file with one sentence on what you did, to the person who gave you the
   installer.

Send them privately, not in a public issue. Addresses and keys are taken out of the log, but it can
still name what you were watching.
