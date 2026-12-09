local _, core = ...;

local GetConfig = core.GetConfig;
local hookedChatFrames = setmetatable({}, { __mode = "k" });
local chatMessageMetadata = setmetatable({}, { __mode = "k" });

local function IsTimestamp(value)
	return not (issecretvalue and issecretvalue(value)) and type(value) == "number" and value > 0;
end;

local function GetTimestampText(timestamp, chatFrame)
	timestamp = timestamp or time();
	if not GetConfig(chatFrame, "chitChatTimestampLocalTime") then
		local serverHour, serverMinute = GetGameTime();
		local localHour = tonumber(date("%H"));
		local localMinute = tonumber(date("%M"));
		local minuteOffset = serverHour * 60 + serverMinute - localHour * 60 - localMinute;
		if minuteOffset > 720 then
			minuteOffset = minuteOffset - 1440;
		elseif minuteOffset < -720 then
			minuteOffset = minuteOffset + 1440;
		end;
		timestamp = timestamp + minuteOffset * 60;
	end;

	local format = GetConfig(chatFrame, "chitChatTimestamp24Hour") and "%H:%M" or "%I:%M %p";
	local color = GetConfig(chatFrame, "chitChatTimestampColor");
	if type(color) ~= "table" then
		color = { r = 0, g = 0, b = 0, a = 0 };
	else
		for _, channel in ipairs({ "r", "g", "b" }) do
			local value = color[channel];
			if type(value) ~= "number" or value ~= value or value < 0 or value > 1 then
				color[channel] = 0;
			end;
		end;
	end;
	core.SetConfig(chatFrame, "chitChatTimestampColor", color);
	local colorCode = string.format(
		"%02x%02x%02x",
		math.floor(color.r * 255 + 0.5),
		math.floor(color.g * 255 + 0.5),
		math.floor(color.b * 255 + 0.5)
	);
	return "|cff" .. colorCode .. "[" .. date(format, timestamp) .. "]|r";
end;

function core:GetTimestampText(timestamp, chatFrame)
	return GetTimestampText(timestamp, chatFrame);
end;

-- Removes timestamp prefixes this addon added (e.g. persisted in saved history).
local function StripTimestamp(text)
	if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then
		return text;
	end;
	return (text:gsub("|c%x%x%x%x%x%x%x%x%[%d%d?:%d%d[^%]|]*%]|r ?", ""));
end;

local function SeedChatMessageMetadata(chatFrame)
	if chatMessageMetadata[chatFrame] then
		return;
	end;

	local messages = {};
	if chatFrame.GetNumMessages and chatFrame.GetMessageInfo then
		for messageIndex = 1, chatFrame:GetNumMessages() do
			local message = core.GetChatMessageInfo(chatFrame, messageIndex);
			messages[#messages + 1] = {
				text = type(message) == "string" and not (issecretvalue and issecretvalue(message))
					and StripTimestamp(message) or nil,
			};
		end;
	end;
	chatMessageMetadata[chatFrame] = messages;
end;

function core:GetChatMessageTimestamp(chatFrame, messageIndex)
	local messages = chatMessageMetadata[chatFrame];
	local message = messages and messages[messageIndex];
	if message then
		return message.timestamp, message.text;
	end;
end;

function core:BackFillChatMessage(chatFrame, text, r, g, b, timestamp)
	local messageCount = chatFrame:GetNumMessages();
	-- chatframe's lua addmessage override bypasses the intrinsic secure method
	chatFrame:BackFillMessage(text, r, g, b);
	if chatFrame:GetNumMessages() > messageCount then
		table.insert(chatMessageMetadata[chatFrame], 1, {
			text = StripTimestamp(text),
			timestamp = IsTimestamp(timestamp) and timestamp or nil,
		});
	end;
end;

function core:ResetChatMessageMetadata(chatFrame)
	chatMessageMetadata[chatFrame] = {};
end;

function core:GetChatMessageText(chatFrame, messageIndex, text)
	if type(text) ~= "string" then
		return text;
	end;
	local timestamp = self:GetChatMessageTimestamp(chatFrame, messageIndex);
	text = StripTimestamp(text);
	if GetConfig(chatFrame, "chitChatShowTimestamps") and IsTimestamp(timestamp) then
		local gap = GetConfig(chatFrame, "chitChatTimestampGap") and " " or "";
		return GetTimestampText(timestamp, chatFrame) .. gap .. text;
	end;
	return text;
end;

local function RecordMessage(chatFrame, message)
	local timestamp = time();
	local recordableMessage = type(message) == "string"
		and not (issecretvalue and issecretvalue(message));
	local rawMessage;
	if recordableMessage then
		rawMessage = StripTimestamp(message);
	end;

	local messages = chatMessageMetadata[chatFrame];
	messages[#messages + 1] = {
		text = recordableMessage and rawMessage or nil,
		timestamp = IsTimestamp(timestamp) and timestamp or nil,
	};
	local messageCount = chatFrame.GetNumMessages and chatFrame:GetNumMessages();
	if type(messageCount) == "number" then
		while #messages > messageCount do
			table.remove(messages, 1);
		end;
	end;
	core:MarkChatTabUnread(chatFrame);
end;

local function RefreshVisibleTimestamps(chatFrame)
	local messageCount = chatFrame:GetNumMessages();
	local scrollOffset = chatFrame:GetScrollOffset();
	for lineIndex, line in ipairs(chatFrame.visibleLines) do
		local messageIndex = messageCount - scrollOffset - lineIndex + 1;
		if messageIndex > 0 then
			local text = core.GetChatMessageInfo(chatFrame, messageIndex);
			if type(text) == "string" then
				line:SetText(core:GetChatMessageText(chatFrame, messageIndex, text));
			end;
		end;
	end;
end;

function core:InitializeTimestamps(chatFrame)
	if not chatFrame or hookedChatFrames[chatFrame] then
		return;
	end;

	if type(chatFrame.AddMessage) ~= "function" then
		return;
	end;
	SeedChatMessageMetadata(chatFrame);
	-- replacing addmessage taints blizzard's caller and breaks the battleground join queue
	hooksecurefunc(chatFrame, "AddMessage", RecordMessage);
	chatFrame:AddOnDisplayRefreshedCallback(RefreshVisibleTimestamps);
	hookedChatFrames[chatFrame] = true;
	chatFrame:MarkDisplayDirty();
end;

function core:RefreshChatTimestamps()
	for index = 1, core.GetChatWindowCount() do
		local chatFrame = _G["ChatFrame" .. index];
		if chatFrame and hookedChatFrames[chatFrame] then
			chatFrame:MarkDisplayDirty();
		end;
	end;
end;
