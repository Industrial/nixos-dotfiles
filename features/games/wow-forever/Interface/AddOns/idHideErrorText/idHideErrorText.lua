-- The red errors arrive as UI_ERROR_MESSAGE, quest progress and the like as UI_INFO_MESSAGE: drop only the first from the error frame. Other addons listening for the event are not affected.
UIErrorsFrame:UnregisterEvent("UI_ERROR_MESSAGE")
