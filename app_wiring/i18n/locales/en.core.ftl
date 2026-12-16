start-failed = The app could not open its data: { $reason }

# The start-failed screen: what to do, per reason the open failed.
start-failed-storage-full = The device's storage is full. Free some space, then try again.
start-failed-no-access = The app cannot reach its data right now. Unlock the device or restart it, check that the app may use its storage, then try again.
start-failed-unreadable = The app's data cannot be read. You can start fresh: the app starts empty and keeps the old data aside on this device.
start-failed-newer-version = The app's data was saved by a newer version of the app. Update the app to open it.
start-failed-bug = The app could not open because of a mistake in the app. Please report it, with the error text below.
start-failed-other = Something kept the app from opening its data.

# The sample app's texts.
no-todos = Nothing to do.
open-todos = { $count ->
    [one] { $count } open todo
   *[other] { $count } open todos
}
title-empty = A todo needs a title.
title-too-long = A title has at most { NUMBER($max) } characters.
