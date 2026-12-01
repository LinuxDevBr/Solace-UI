for _, GlobalName in ipairs({ "Solace", "SolaceInstance" }) do
	local PreviousSolace = getgenv()[GlobalName]
	if type(PreviousSolace) == "table" and type(PreviousSolace.Destroy) == "function" then
		pcall(PreviousSolace.Destroy)
	end
end
getgenv().SolaceInstance = nil
getgenv().IsRunning = nil

local clone = cloneref or clonereference or function(x)
	return x
end

local CoreGui = clone(game:GetService("CoreGui"))
local HttpService = clone(game:GetService("HttpService"))
local Players = clone(game:GetService("Players"))
local RunService = clone(game:GetService("RunService"))
local TweenService = clone(game:GetService("TweenService"))
local UserInputService = clone(game:GetService("UserInputService"))
local GuiService = clone(game:GetService("GuiService"))

local LocalPlayer = Players.LocalPlayer

local readfile = readfile
local writefile = writefile
local isfolder = isfolder
local makefolder = makefolder
local delfile = delfile
local listfiles = listfiles
local getcustomasset = getcustomasset or getsynasset

local function EnsureFolder(folder)
	if not isfolder then
		return
	end
	local ok, has = pcall(isfolder, folder)
	if not ok or not has then
		pcall(makefolder, folder)
	end
end

local function WriteFile(path, data)
	if not writefile then
		return false
	end
	return (pcall(writefile, path, data))
end

local function ReadFile(path)
	if not readfile then
		return nil
	end
	local ok, data = pcall(readfile, path)
	if ok and data and data ~= "" then
		return data
	end
	return nil
end

local function DeleteFile(path)
	if not delfile then
		return false
	end
	return (pcall(delfile, path))
end

local function ListFiles(folder)
	if not listfiles then
		return {}
	end
	local ok, files = pcall(listfiles, folder)
	if ok and files then
		return files
	end
	return {}
end

local TrackedConnections = {}
local TrackedTweens = setmetatable({}, { __mode = "k" })
local IsDestroyed = false
local ConnectionCount = 0

local function TrackConnection(c)
	if c then
		table.insert(TrackedConnections, c)
		ConnectionCount = ConnectionCount + 1
		if ConnectionCount >= 200 then
			ConnectionCount = 0
			local alive = {}
			for _, connection in ipairs(TrackedConnections) do
				if connection.Connected then
					table.insert(alive, connection)
				end
			end
			TrackedConnections = alive
		end
	end
	return c
end

local function TrackTween(t)
	if t then
		TrackedTweens[t] = true
	end
	return t
end

local function AllowColonCall(owner, fn)
	return function(first, ...)
		if first == owner then
			return fn(...)
		end
		return fn(first, ...)
	end
end

local Solace = {}

local ConfigAliases = {
	Id = { "Flag" },
	Default = { "CurrentKeybind" },
	Hold = { "HoldToInteract" },
	Section = { "SectionText" },
	ServiceId = { "Service" },
	Description = { "Note" },
	Providers = { "API" },
}

local function ApplyAliases(config)
	local result = {}
	if type(config) == "table" then
		for key, value in pairs(config) do
			result[key] = value
		end
	end
	for canonical, aliases in pairs(ConfigAliases) do
		if result[canonical] == nil then
			for _, alias in ipairs(aliases) do
				if result[alias] ~= nil then
					result[canonical] = result[alias]
					break
				end
			end
		end
	end
	return result
end

local function CreateElement(instance, ElementType, config, methods)
	instance.Name = ElementType
	local handle = { Instance = instance, Type = ElementType, Name = config and (config.Name or config.Title) }
	for key, value in pairs(methods or {}) do
		handle[key] = AllowColonCall(handle, value)
	end
	if handle.SetValue and not handle.Set then
		handle.Set = handle.SetValue
	end
	if handle.GetValue and not handle.Get then
		handle.Get = handle.GetValue
	end
	local CustomSetName = handle.SetName
	handle.SetName = AllowColonCall(handle, function(NewName)
		NewName = tostring(NewName)
		if CustomSetName then
			CustomSetName(NewName)
		else
			local OldName = handle.Name
			for _, descendant in ipairs(instance:GetDescendants()) do
				if (descendant:IsA("TextLabel") or descendant:IsA("TextButton")) and descendant.Text == OldName then
					descendant.Text = NewName
					break
				end
			end
		end
		handle.Name = NewName
	end)
	handle.GetName = AllowColonCall(handle, function()
		return handle.Name
	end)
	local CustomSetVisible = handle.SetVisible
	handle.SetVisible = AllowColonCall(handle, function(visible)
		visible = visible and true or false
		if CustomSetVisible then
			CustomSetVisible(visible)
		end
		instance.Visible = visible
	end)
	local CustomDestroy = handle.Destroy
	handle.Destroy = AllowColonCall(handle, function()
		if CustomDestroy then
			CustomDestroy()
		end
		for index = #Solace.SavedElements, 1, -1 do
			local saved = Solace.SavedElements[index]
			if saved.Element and saved.Element.Instance == instance then
				table.remove(Solace.SavedElements, index)
			end
		end
		instance:Destroy()
	end)
	return setmetatable(handle, { __index = instance })
end

local function OnTap(objects, OnPress)
	local pressing = false
	local PressStart = nil
	local moved = false
	local ActiveInput = nil
	for _, object in ipairs(objects) do
		TrackConnection(object.InputBegan:Connect(function(input)
			if
				(
					input.UserInputType == Enum.UserInputType.Touch
					or input.UserInputType == Enum.UserInputType.MouseButton1
				) and input.UserInputState == Enum.UserInputState.Begin
			then
				pressing = true
				PressStart = input.Position
				moved = false
				ActiveInput = input
			end
		end))
		TrackConnection(object.InputChanged:Connect(function(input)
			if
				pressing
				and PressStart
				and ActiveInput
				and (
					input.UserInputType == Enum.UserInputType.Touch
					or input.UserInputType == Enum.UserInputType.MouseMovement
				)
			then
				local delta = input.Position - PressStart
				if math.abs(delta.X) > 5 or math.abs(delta.Y) > 5 then
					moved = true
				end
			end
		end))
		TrackConnection(object.InputEnded:Connect(function(input)
			if
				(
					input.UserInputType == Enum.UserInputType.Touch
					or input.UserInputType == Enum.UserInputType.MouseButton1
				)
				and pressing
				and ActiveInput == input
			then
				pressing = false
				ActiveInput = nil
				if not moved then
					OnPress()
				end
				moved = false
			end
		end))
	end
end

local Icons = {
	["accessibility"] = "rbxassetid://10709751939",
	["activity"] = "rbxassetid://10709752035",
	["air-vent"] = "rbxassetid://10709752131",
	["airplay"] = "rbxassetid://10709752254",
	["alarm-check"] = "rbxassetid://10709752405",
	["alarm-clock"] = "rbxassetid://10709752630",
	["alarm-clock-off"] = "rbxassetid://10709752508",
	["alarm-minus"] = "rbxassetid://10709752732",
	["alarm-plus"] = "rbxassetid://10709752825",
	["album"] = "rbxassetid://10709752906",
	["alert-circle"] = "rbxassetid://10709752996",
	["alert-octagon"] = "rbxassetid://10709753064",
	["alert-triangle"] = "rbxassetid://10709753149",
	["align-center"] = "rbxassetid://10709753570",
	["align-center-horizontal"] = "rbxassetid://10709753272",
	["align-center-vertical"] = "rbxassetid://10709753421",
	["align-end-horizontal"] = "rbxassetid://10709753692",
	["align-end-vertical"] = "rbxassetid://10709753808",
	["align-horizontal-distribute-center"] = "rbxassetid://10747779791",
	["align-horizontal-distribute-end"] = "rbxassetid://10747784534",
	["align-horizontal-distribute-start"] = "rbxassetid://10709754118",
	["align-horizontal-justify-center"] = "rbxassetid://10709754204",
	["align-horizontal-justify-end"] = "rbxassetid://10709754317",
	["align-horizontal-justify-start"] = "rbxassetid://10709754436",
	["align-horizontal-space-around"] = "rbxassetid://10709754590",
	["align-horizontal-space-between"] = "rbxassetid://10709754749",
	["align-justify"] = "rbxassetid://10709759610",
	["align-left"] = "rbxassetid://10709759764",
	["align-right"] = "rbxassetid://10709759895",
	["align-start-horizontal"] = "rbxassetid://10709760051",
	["align-start-vertical"] = "rbxassetid://10709760244",
	["align-vertical-distribute-center"] = "rbxassetid://10709760351",
	["align-vertical-distribute-end"] = "rbxassetid://10709760434",
	["align-vertical-distribute-start"] = "rbxassetid://10709760612",
	["align-vertical-justify-center"] = "rbxassetid://10709760814",
	["align-vertical-justify-end"] = "rbxassetid://10709761003",
	["align-vertical-justify-start"] = "rbxassetid://10709761176",
	["align-vertical-space-around"] = "rbxassetid://10709761324",
	["align-vertical-space-between"] = "rbxassetid://10709761434",
	["anchor"] = "rbxassetid://10709761530",
	["angry"] = "rbxassetid://10709761629",
	["annoyed"] = "rbxassetid://10709761722",
	["aperture"] = "rbxassetid://10709761813",
	["apple"] = "rbxassetid://10709761889",
	["archive"] = "rbxassetid://10709762233",
	["archive-restore"] = "rbxassetid://10709762058",
	["armchair"] = "rbxassetid://10709762327",
	["arrow-big-down"] = "rbxassetid://10747796644",
	["arrow-big-left"] = "rbxassetid://10709762574",
	["arrow-big-right"] = "rbxassetid://10709762727",
	["arrow-big-up"] = "rbxassetid://10709762879",
	["arrow-down"] = "rbxassetid://10709767827",
	["arrow-down-circle"] = "rbxassetid://10709763034",
	["arrow-down-left"] = "rbxassetid://10709767656",
	["arrow-down-right"] = "rbxassetid://10709767750",
	["arrow-left"] = "rbxassetid://10709768114",
	["arrow-left-circle"] = "rbxassetid://10709767936",
	["arrow-left-right"] = "rbxassetid://10709768019",
	["arrow-right"] = "rbxassetid://10709768347",
	["arrow-right-circle"] = "rbxassetid://10709768226",
	["arrow-up"] = "rbxassetid://10709768939",
	["arrow-up-circle"] = "rbxassetid://10709768432",
	["arrow-up-down"] = "rbxassetid://10709768538",
	["arrow-up-left"] = "rbxassetid://10709768661",
	["arrow-up-right"] = "rbxassetid://10709768787",
	["asterisk"] = "rbxassetid://10709769095",
	["at-sign"] = "rbxassetid://10709769286",
	["award"] = "rbxassetid://10709769406",
	["axe"] = "rbxassetid://10709769508",
	["axis-3d"] = "rbxassetid://10709769598",
	["baby"] = "rbxassetid://10709769732",
	["backpack"] = "rbxassetid://10709769841",
	["baggage-claim"] = "rbxassetid://10709769935",
	["banana"] = "rbxassetid://10709770005",
	["banknote"] = "rbxassetid://10709770178",
	["bar-chart"] = "rbxassetid://10709773755",
	["bar-chart-2"] = "rbxassetid://10709770317",
	["bar-chart-3"] = "rbxassetid://10709770431",
	["bar-chart-4"] = "rbxassetid://10709770560",
	["bar-chart-horizontal"] = "rbxassetid://10709773669",
	["barcode"] = "rbxassetid://10747360675",
	["baseline"] = "rbxassetid://10709773863",
	["bath"] = "rbxassetid://10709773963",
	["battery"] = "rbxassetid://10709774640",
	["battery-charging"] = "rbxassetid://10709774068",
	["battery-full"] = "rbxassetid://10709774206",
	["battery-low"] = "rbxassetid://10709774370",
	["battery-medium"] = "rbxassetid://10709774513",
	["beaker"] = "rbxassetid://10709774756",
	["bed"] = "rbxassetid://10709775036",
	["bed-double"] = "rbxassetid://10709774864",
	["bed-single"] = "rbxassetid://10709774968",
	["beer"] = "rbxassetid://10709775167",
	["bell"] = "rbxassetid://10709775704",
	["bell-minus"] = "rbxassetid://10709775241",
	["bell-off"] = "rbxassetid://10709775320",
	["bell-plus"] = "rbxassetid://10709775448",
	["bell-ring"] = "rbxassetid://10709775560",
	["bike"] = "rbxassetid://10709775894",
	["binary"] = "rbxassetid://10709776050",
	["bitcoin"] = "rbxassetid://10709776126",
	["bluetooth"] = "rbxassetid://10709776655",
	["bluetooth-connected"] = "rbxassetid://10709776240",
	["bluetooth-off"] = "rbxassetid://10709776344",
	["bluetooth-searching"] = "rbxassetid://10709776501",
	["bold"] = "rbxassetid://10747813908",
	["bomb"] = "rbxassetid://10709781460",
	["bone"] = "rbxassetid://10709781605",
	["book"] = "rbxassetid://10709781824",
	["book-open"] = "rbxassetid://10709781717",
	["bookmark"] = "rbxassetid://10709782154",
	["bookmark-minus"] = "rbxassetid://10709781919",
	["bookmark-plus"] = "rbxassetid://10709782044",
	["bot"] = "rbxassetid://10709782230",
	["box"] = "rbxassetid://10709782497",
	["box-select"] = "rbxassetid://10709782342",
	["boxes"] = "rbxassetid://10709782582",
	["briefcase"] = "rbxassetid://10709782662",
	["brush"] = "rbxassetid://10709782758",
	["bug"] = "rbxassetid://10709782845",
	["building"] = "rbxassetid://10709783051",
	["building-2"] = "rbxassetid://10709782939",
	["bus"] = "rbxassetid://10709783137",
	["cake"] = "rbxassetid://10709783217",
	["calculator"] = "rbxassetid://10709783311",
	["calendar"] = "rbxassetid://10709789505",
	["calendar-check"] = "rbxassetid://10709783474",
	["calendar-check-2"] = "rbxassetid://10709783392",
	["calendar-clock"] = "rbxassetid://10709783577",
	["calendar-days"] = "rbxassetid://10709783673",
	["calendar-heart"] = "rbxassetid://10709783835",
	["calendar-minus"] = "rbxassetid://10709783959",
	["calendar-off"] = "rbxassetid://10709788784",
	["calendar-plus"] = "rbxassetid://10709788937",
	["calendar-range"] = "rbxassetid://10709789053",
	["calendar-search"] = "rbxassetid://10709789200",
	["calendar-x"] = "rbxassetid://10709789407",
	["calendar-x-2"] = "rbxassetid://10709789329",
	["camera"] = "rbxassetid://10709789686",
	["camera-off"] = "rbxassetid://10747822677",
	["car"] = "rbxassetid://10709789810",
	["carrot"] = "rbxassetid://10709789960",
	["cast"] = "rbxassetid://10709790097",
	["charge"] = "rbxassetid://10709790202",
	["check"] = "rbxassetid://10709790644",
	["check-circle"] = "rbxassetid://10709790387",
	["check-circle-2"] = "rbxassetid://10709790298",
	["check-square"] = "rbxassetid://10709790537",
	["chef-hat"] = "rbxassetid://10709790757",
	["cherry"] = "rbxassetid://10709790875",
	["chevron-down"] = "rbxassetid://10709790948",
	["chevron-first"] = "rbxassetid://10709791015",
	["chevron-last"] = "rbxassetid://10709791130",
	["chevron-left"] = "rbxassetid://10709791281",
	["chevron-right"] = "rbxassetid://10709791437",
	["chevron-up"] = "rbxassetid://10709791523",
	["chevrons-down"] = "rbxassetid://10709796864",
	["chevrons-down-up"] = "rbxassetid://10709791632",
	["chevrons-left"] = "rbxassetid://10709797151",
	["chevrons-left-right"] = "rbxassetid://10709797006",
	["chevrons-right"] = "rbxassetid://10709797382",
	["chevrons-right-left"] = "rbxassetid://10709797274",
	["chevrons-up"] = "rbxassetid://10709797622",
	["chevrons-up-down"] = "rbxassetid://10709797508",
	["chrome"] = "rbxassetid://10709797725",
	["circle"] = "rbxassetid://10709798174",
	["circle-dot"] = "rbxassetid://10709797837",
	["circle-ellipsis"] = "rbxassetid://10709797985",
	["circle-slashed"] = "rbxassetid://10709798100",
	["citrus"] = "rbxassetid://10709798276",
	["clapperboard"] = "rbxassetid://10709798350",
	["clipboard"] = "rbxassetid://10709799288",
	["clipboard-check"] = "rbxassetid://10709798443",
	["clipboard-copy"] = "rbxassetid://10709798574",
	["clipboard-edit"] = "rbxassetid://10709798682",
	["clipboard-list"] = "rbxassetid://10709798792",
	["clipboard-signature"] = "rbxassetid://10709798890",
	["clipboard-type"] = "rbxassetid://10709798999",
	["clipboard-x"] = "rbxassetid://10709799124",
	["clock"] = "rbxassetid://10709805144",
	["clock-1"] = "rbxassetid://10709799535",
	["clock-10"] = "rbxassetid://10709799718",
	["clock-11"] = "rbxassetid://10709799818",
	["clock-12"] = "rbxassetid://10709799962",
	["clock-2"] = "rbxassetid://10709803876",
	["clock-3"] = "rbxassetid://10709803989",
	["clock-4"] = "rbxassetid://10709804164",
	["clock-5"] = "rbxassetid://10709804291",
	["clock-6"] = "rbxassetid://10709804435",
	["clock-7"] = "rbxassetid://10709804599",
	["clock-8"] = "rbxassetid://10709804784",
	["clock-9"] = "rbxassetid://10709804996",
	["cloud"] = "rbxassetid://10709806740",
	["cloud-cog"] = "rbxassetid://10709805262",
	["cloud-drizzle"] = "rbxassetid://10709805371",
	["cloud-fog"] = "rbxassetid://10709805477",
	["cloud-hail"] = "rbxassetid://10709805596",
	["cloud-lightning"] = "rbxassetid://10709805727",
	["cloud-moon"] = "rbxassetid://10709805942",
	["cloud-moon-rain"] = "rbxassetid://10709805838",
	["cloud-off"] = "rbxassetid://10709806060",
	["cloud-rain"] = "rbxassetid://10709806277",
	["cloud-rain-wind"] = "rbxassetid://10709806166",
	["cloud-snow"] = "rbxassetid://10709806374",
	["cloud-sun"] = "rbxassetid://10709806631",
	["cloud-sun-rain"] = "rbxassetid://10709806475",
	["cloudy"] = "rbxassetid://10709806859",
	["clover"] = "rbxassetid://10709806995",
	["code"] = "rbxassetid://10709810463",
	["code-2"] = "rbxassetid://10709807111",
	["codepen"] = "rbxassetid://10709810534",
	["codesandbox"] = "rbxassetid://10709810676",
	["coffee"] = "rbxassetid://10709810814",
	["cog"] = "rbxassetid://10709810948",
	["coins"] = "rbxassetid://10709811110",
	["columns"] = "rbxassetid://10709811261",
	["command"] = "rbxassetid://10709811365",
	["compass"] = "rbxassetid://10709811445",
	["component"] = "rbxassetid://10709811595",
	["concierge-bell"] = "rbxassetid://10709811706",
	["connection"] = "rbxassetid://10747361219",
	["contact"] = "rbxassetid://10709811834",
	["contrast"] = "rbxassetid://10709811939",
	["cookie"] = "rbxassetid://10709812067",
	["copy"] = "rbxassetid://10709812159",
	["copyleft"] = "rbxassetid://10709812251",
	["copyright"] = "rbxassetid://10709812311",
	["corner-down-left"] = "rbxassetid://10709812396",
	["corner-down-right"] = "rbxassetid://10709812485",
	["corner-left-down"] = "rbxassetid://10709812632",
	["corner-left-up"] = "rbxassetid://10709812784",
	["corner-right-down"] = "rbxassetid://10709812939",
	["corner-right-up"] = "rbxassetid://10709813094",
	["corner-up-left"] = "rbxassetid://10709813185",
	["corner-up-right"] = "rbxassetid://10709813281",
	["cpu"] = "rbxassetid://10709813383",
	["croissant"] = "rbxassetid://10709818125",
	["crop"] = "rbxassetid://10709818245",
	["cross"] = "rbxassetid://10709818399",
	["crosshair"] = "rbxassetid://10709818534",
	["crown"] = "rbxassetid://10709818626",
	["cup-soda"] = "rbxassetid://10709818763",
	["curly-braces"] = "rbxassetid://10709818847",
	["currency"] = "rbxassetid://10709818931",
	["database"] = "rbxassetid://10709818996",
	["delete"] = "rbxassetid://10709819059",
	["diamond"] = "rbxassetid://10709819149",
	["dice-1"] = "rbxassetid://10709819266",
	["dice-2"] = "rbxassetid://10709819361",
	["dice-3"] = "rbxassetid://10709819508",
	["dice-4"] = "rbxassetid://10709819670",
	["dice-5"] = "rbxassetid://10709819801",
	["dice-6"] = "rbxassetid://10709819896",
	["dices"] = "rbxassetid://10723343321",
	["diff"] = "rbxassetid://10723343416",
	["disc"] = "rbxassetid://10723343537",
	["divide"] = "rbxassetid://10723343805",
	["divide-circle"] = "rbxassetid://10723343636",
	["divide-square"] = "rbxassetid://10723343737",
	["dollar-sign"] = "rbxassetid://10723343958",
	["download"] = "rbxassetid://10723344270",
	["download-cloud"] = "rbxassetid://10723344088",
	["droplet"] = "rbxassetid://10723344432",
	["droplets"] = "rbxassetid://10734883356",
	["drumstick"] = "rbxassetid://10723344737",
	["edit"] = "rbxassetid://10734883598",
	["edit-2"] = "rbxassetid://10723344885",
	["edit-3"] = "rbxassetid://10723345088",
	["egg"] = "rbxassetid://10723345518",
	["egg-fried"] = "rbxassetid://10723345347",
	["electricity"] = "rbxassetid://10723345749",
	["electricity-off"] = "rbxassetid://10723345643",
	["equal"] = "rbxassetid://10723345990",
	["equal-not"] = "rbxassetid://10723345866",
	["eraser"] = "rbxassetid://10723346158",
	["euro"] = "rbxassetid://10723346372",
	["expand"] = "rbxassetid://10723346553",
	["external-link"] = "rbxassetid://10723346684",
	["eye"] = "rbxassetid://10723346959",
	["eye-off"] = "rbxassetid://10723346871",
	["factory"] = "rbxassetid://10723347051",
	["fan"] = "rbxassetid://10723354359",
	["fast-forward"] = "rbxassetid://10723354521",
	["feather"] = "rbxassetid://10723354671",
	["figma"] = "rbxassetid://10723354801",
	["file"] = "rbxassetid://10723374641",
	["file-archive"] = "rbxassetid://10723354921",
	["file-audio"] = "rbxassetid://10723355148",
	["file-audio-2"] = "rbxassetid://10723355026",
	["file-axis-3d"] = "rbxassetid://10723355272",
	["file-badge"] = "rbxassetid://10723355622",
	["file-badge-2"] = "rbxassetid://10723355451",
	["file-bar-chart"] = "rbxassetid://10723355887",
	["file-bar-chart-2"] = "rbxassetid://10723355746",
	["file-box"] = "rbxassetid://10723355989",
	["file-check"] = "rbxassetid://10723356210",
	["file-check-2"] = "rbxassetid://10723356100",
	["file-clock"] = "rbxassetid://10723356329",
	["file-code"] = "rbxassetid://10723356507",
	["file-cog"] = "rbxassetid://10723356830",
	["file-cog-2"] = "rbxassetid://10723356676",
	["file-diff"] = "rbxassetid://10723357039",
	["file-digit"] = "rbxassetid://10723357151",
	["file-down"] = "rbxassetid://10723357322",
	["file-edit"] = "rbxassetid://10723357495",
	["file-heart"] = "rbxassetid://10723357637",
	["file-image"] = "rbxassetid://10723357790",
	["file-input"] = "rbxassetid://10723357933",
	["file-json"] = "rbxassetid://10723364435",
	["file-json-2"] = "rbxassetid://10723364361",
	["file-key"] = "rbxassetid://10723364605",
	["file-key-2"] = "rbxassetid://10723364515",
	["file-line-chart"] = "rbxassetid://10723364725",
	["file-lock"] = "rbxassetid://10723364957",
	["file-lock-2"] = "rbxassetid://10723364861",
	["file-minus"] = "rbxassetid://10723365254",
	["file-minus-2"] = "rbxassetid://10723365086",
	["file-output"] = "rbxassetid://10723365457",
	["file-pie-chart"] = "rbxassetid://10723365598",
	["file-plus"] = "rbxassetid://10723365877",
	["file-plus-2"] = "rbxassetid://10723365766",
	["file-question"] = "rbxassetid://10723365987",
	["file-scan"] = "rbxassetid://10723366167",
	["file-search"] = "rbxassetid://10723366550",
	["file-search-2"] = "rbxassetid://10723366340",
	["file-signature"] = "rbxassetid://10723366741",
	["file-spreadsheet"] = "rbxassetid://10723366962",
	["file-symlink"] = "rbxassetid://10723367098",
	["file-terminal"] = "rbxassetid://10723367244",
	["file-text"] = "rbxassetid://10723367380",
	["file-type"] = "rbxassetid://10723367606",
	["file-type-2"] = "rbxassetid://10723367509",
	["file-up"] = "rbxassetid://10723367734",
	["file-video"] = "rbxassetid://10723373884",
	["file-video-2"] = "rbxassetid://10723367834",
	["file-volume"] = "rbxassetid://10723374172",
	["file-volume-2"] = "rbxassetid://10723374030",
	["file-warning"] = "rbxassetid://10723374276",
	["file-x"] = "rbxassetid://10723374544",
	["file-x-2"] = "rbxassetid://10723374378",
	["files"] = "rbxassetid://10723374759",
	["film"] = "rbxassetid://10723374981",
	["filter"] = "rbxassetid://10723375128",
	["fingerprint"] = "rbxassetid://10723375250",
	["flag"] = "rbxassetid://10723375890",
	["flag-off"] = "rbxassetid://10723375443",
	["flag-triangle-left"] = "rbxassetid://10723375608",
	["flag-triangle-right"] = "rbxassetid://10723375727",
	["flame"] = "rbxassetid://10723376114",
	["flashlight"] = "rbxassetid://10723376471",
	["flashlight-off"] = "rbxassetid://10723376365",
	["flask-conical"] = "rbxassetid://10734883986",
	["flask-round"] = "rbxassetid://10723376614",
	["flip-horizontal"] = "rbxassetid://10723376884",
	["flip-horizontal-2"] = "rbxassetid://10723376745",
	["flip-vertical"] = "rbxassetid://10723377138",
	["flip-vertical-2"] = "rbxassetid://10723377026",
	["flower"] = "rbxassetid://10747830374",
	["flower-2"] = "rbxassetid://10723377305",
	["focus"] = "rbxassetid://10723377537",
	["folder"] = "rbxassetid://10723387563",
	["folder-archive"] = "rbxassetid://10723384478",
	["folder-check"] = "rbxassetid://10723384605",
	["folder-clock"] = "rbxassetid://10723384731",
	["folder-closed"] = "rbxassetid://10723384893",
	["folder-cog"] = "rbxassetid://10723385213",
	["folder-cog-2"] = "rbxassetid://10723385036",
	["folder-down"] = "rbxassetid://10723385338",
	["folder-edit"] = "rbxassetid://10723385445",
	["folder-heart"] = "rbxassetid://10723385545",
	["folder-input"] = "rbxassetid://10723385721",
	["folder-key"] = "rbxassetid://10723385848",
	["folder-lock"] = "rbxassetid://10723386005",
	["folder-minus"] = "rbxassetid://10723386127",
	["folder-open"] = "rbxassetid://10723386277",
	["folder-output"] = "rbxassetid://10723386386",
	["folder-plus"] = "rbxassetid://10723386531",
	["folder-search"] = "rbxassetid://10723386787",
	["folder-search-2"] = "rbxassetid://10723386674",
	["folder-symlink"] = "rbxassetid://10723386930",
	["folder-tree"] = "rbxassetid://10723387085",
	["folder-up"] = "rbxassetid://10723387265",
	["folder-x"] = "rbxassetid://10723387448",
	["folders"] = "rbxassetid://10723387721",
	["form-input"] = "rbxassetid://10723387841",
	["forward"] = "rbxassetid://10723388016",
	["frame"] = "rbxassetid://10723394389",
	["framer"] = "rbxassetid://10723394565",
	["frown"] = "rbxassetid://10723394681",
	["fuel"] = "rbxassetid://10723394846",
	["function-square"] = "rbxassetid://10723395041",
	["gamepad"] = "rbxassetid://10723395457",
	["gamepad-2"] = "rbxassetid://10723395215",
	["gauge"] = "rbxassetid://10723395708",
	["gavel"] = "rbxassetid://10723395896",
	["gem"] = "rbxassetid://10723396000",
	["ghost"] = "rbxassetid://10723396107",
	["gift"] = "rbxassetid://10723396402",
	["gift-card"] = "rbxassetid://10723396225",
	["git-branch"] = "rbxassetid://10723396676",
	["git-branch-plus"] = "rbxassetid://10723396542",
	["git-commit"] = "rbxassetid://10723396812",
	["git-compare"] = "rbxassetid://10723396954",
	["git-fork"] = "rbxassetid://10723397049",
	["git-merge"] = "rbxassetid://10723397165",
	["git-pull-request"] = "rbxassetid://10723397431",
	["git-pull-request-closed"] = "rbxassetid://10723397268",
	["git-pull-request-draft"] = "rbxassetid://10734884302",
	["glass"] = "rbxassetid://10723397788",
	["glass-2"] = "rbxassetid://10723397529",
	["glass-water"] = "rbxassetid://10723397678",
	["glasses"] = "rbxassetid://10723397895",
	["globe"] = "rbxassetid://10723404337",
	["globe-2"] = "rbxassetid://10723398002",
	["grab"] = "rbxassetid://10723404472",
	["graduation-cap"] = "rbxassetid://10723404691",
	["grape"] = "rbxassetid://10723404822",
	["grid"] = "rbxassetid://10723404936",
	["grip-horizontal"] = "rbxassetid://10723405089",
	["grip-vertical"] = "rbxassetid://10723405236",
	["hammer"] = "rbxassetid://10723405360",
	["hand"] = "rbxassetid://10723405649",
	["hand-metal"] = "rbxassetid://10723405508",
	["hard-drive"] = "rbxassetid://10723405749",
	["hard-hat"] = "rbxassetid://10723405859",
	["hash"] = "rbxassetid://10723405975",
	["haze"] = "rbxassetid://10723406078",
	["headphones"] = "rbxassetid://10723406165",
	["heart"] = "rbxassetid://10723406885",
	["heart-crack"] = "rbxassetid://10723406299",
	["heart-handshake"] = "rbxassetid://10723406480",
	["heart-off"] = "rbxassetid://10723406662",
	["heart-pulse"] = "rbxassetid://10723406795",
	["help-circle"] = "rbxassetid://10723406988",
	["hexagon"] = "rbxassetid://10723407092",
	["highlighter"] = "rbxassetid://10723407192",
	["history"] = "rbxassetid://10723407335",
	["home"] = "rbxassetid://10723407389",
	["hourglass"] = "rbxassetid://10723407498",
	["ice-cream"] = "rbxassetid://10723414308",
	["image"] = "rbxassetid://10723415040",
	["image-minus"] = "rbxassetid://10723414487",
	["image-off"] = "rbxassetid://10723414677",
	["image-plus"] = "rbxassetid://10723414827",
	["import"] = "rbxassetid://10723415205",
	["inbox"] = "rbxassetid://10723415335",
	["indent"] = "rbxassetid://10723415494",
	["indian-rupee"] = "rbxassetid://10723415642",
	["infinity"] = "rbxassetid://10723415766",
	["info"] = "rbxassetid://10723415903",
	["inspect"] = "rbxassetid://10723416057",
	["italic"] = "rbxassetid://10723416195",
	["japanese-yen"] = "rbxassetid://10723416363",
	["joystick"] = "rbxassetid://10723416527",
	["key"] = "rbxassetid://10723416652",
	["keyboard"] = "rbxassetid://10723416765",
	["lamp"] = "rbxassetid://10723417513",
	["lamp-ceiling"] = "rbxassetid://10723416922",
	["lamp-desk"] = "rbxassetid://10723417016",
	["lamp-floor"] = "rbxassetid://10723417131",
	["lamp-wall-down"] = "rbxassetid://10723417240",
	["lamp-wall-up"] = "rbxassetid://10723417356",
	["landmark"] = "rbxassetid://10723417608",
	["languages"] = "rbxassetid://10723417703",
	["laptop"] = "rbxassetid://10723423881",
	["laptop-2"] = "rbxassetid://10723417797",
	["lasso"] = "rbxassetid://10723424235",
	["lasso-select"] = "rbxassetid://10723424058",
	["laugh"] = "rbxassetid://10723424372",
	["layers"] = "rbxassetid://10723424505",
	["layout"] = "rbxassetid://10723425376",
	["layout-dashboard"] = "rbxassetid://10723424646",
	["layout-grid"] = "rbxassetid://10723424838",
	["layout-list"] = "rbxassetid://10723424963",
	["layout-template"] = "rbxassetid://10723425187",
	["leaf"] = "rbxassetid://10723425539",
	["library"] = "rbxassetid://10723425615",
	["life-buoy"] = "rbxassetid://10723425685",
	["lightbulb"] = "rbxassetid://10723425852",
	["lightbulb-off"] = "rbxassetid://10723425762",
	["line-chart"] = "rbxassetid://10723426393",
	["link"] = "rbxassetid://10723426722",
	["link-2"] = "rbxassetid://10723426595",
	["link-2-off"] = "rbxassetid://10723426513",
	["list"] = "rbxassetid://10723433811",
	["list-checks"] = "rbxassetid://10734884548",
	["list-end"] = "rbxassetid://10723426886",
	["list-minus"] = "rbxassetid://10723426986",
	["list-music"] = "rbxassetid://10723427081",
	["list-ordered"] = "rbxassetid://10723427199",
	["list-plus"] = "rbxassetid://10723427334",
	["list-start"] = "rbxassetid://10723427494",
	["list-video"] = "rbxassetid://10723427619",
	["list-x"] = "rbxassetid://10723433655",
	["loader"] = "rbxassetid://10723434070",
	["loader-2"] = "rbxassetid://10723433935",
	["locate"] = "rbxassetid://10723434557",
	["locate-fixed"] = "rbxassetid://10723434236",
	["locate-off"] = "rbxassetid://1072334379",
	["lock"] = "rbxassetid://10723434711",
	["log-in"] = "rbxassetid://10723434830",
	["log-out"] = "rbxassetid://10723434906",
	["luggage"] = "rbxassetid://10723434993",
	["magnet"] = "rbxassetid://10723435069",
	["mail"] = "rbxassetid://10734885430",
	["mail-check"] = "rbxassetid://10723435182",
	["mail-minus"] = "rbxassetid://10723435261",
	["mail-open"] = "rbxassetid://10723435342",
	["mail-plus"] = "rbxassetid://10723435443",
	["mail-question"] = "rbxassetid://10723435515",
	["mail-search"] = "rbxassetid://10734884739",
	["mail-warning"] = "rbxassetid://10734885015",
	["mail-x"] = "rbxassetid://10734885247",
	["mails"] = "rbxassetid://10734885614",
	["map"] = "rbxassetid://10734886202",
	["map-pin"] = "rbxassetid://10734886004",
	["map-pin-off"] = "rbxassetid://10734885803",
	["maximize"] = "rbxassetid://10734886735",
	["maximize-2"] = "rbxassetid://10734886496",
	["medal"] = "rbxassetid://10734887072",
	["megaphone"] = "rbxassetid://10734887454",
	["megaphone-off"] = "rbxassetid://10734887311",
	["meh"] = "rbxassetid://10734887603",
	["menu"] = "rbxassetid://10734887784",
	["message-circle"] = "rbxassetid://10734888000",
	["message-square"] = "rbxassetid://10734888228",
	["mic"] = "rbxassetid://10734888864",
	["mic-2"] = "rbxassetid://10734888430",
	["mic-off"] = "rbxassetid://10734888646",
	["microscope"] = "rbxassetid://10734889106",
	["microwave"] = "rbxassetid://10734895076",
	["milestone"] = "rbxassetid://10734895310",
	["minimize"] = "rbxassetid://10734895698",
	["minimize-2"] = "rbxassetid://10734895530",
	["minus"] = "rbxassetid://10734896206",
	["minus-circle"] = "rbxassetid://10734895856",
	["minus-square"] = "rbxassetid://10734896029",
	["monitor"] = "rbxassetid://10734896881",
	["monitor-off"] = "rbxassetid://10734896360",
	["monitor-speaker"] = "rbxassetid://10734896512",
	["moon"] = "rbxassetid://10734897102",
	["more-horizontal"] = "rbxassetid://10734897250",
	["more-vertical"] = "rbxassetid://10734897387",
	["mountain"] = "rbxassetid://10734897956",
	["mountain-snow"] = "rbxassetid://10734897665",
	["mouse"] = "rbxassetid://10734898592",
	["mouse-pointer"] = "rbxassetid://10734898476",
	["mouse-pointer-2"] = "rbxassetid://10734898194",
	["mouse-pointer-click"] = "rbxassetid://10734898355",
	["move"] = "rbxassetid://10734900011",
	["move-3d"] = "rbxassetid://10734898756",
	["move-diagonal"] = "rbxassetid://10734899164",
	["move-diagonal-2"] = "rbxassetid://10734898934",
	["move-horizontal"] = "rbxassetid://10734899414",
	["move-vertical"] = "rbxassetid://10734899821",
	["music"] = "rbxassetid://10734905958",
	["music-2"] = "rbxassetid://10734900215",
	["music-3"] = "rbxassetid://10734905665",
	["music-4"] = "rbxassetid://10734905823",
	["navigation"] = "rbxassetid://10734906744",
	["navigation-2"] = "rbxassetid://10734906332",
	["navigation-2-off"] = "rbxassetid://10734906144",
	["navigation-off"] = "rbxassetid://10734906580",
	["network"] = "rbxassetid://10734906975",
	["newspaper"] = "rbxassetid://10734907168",
	["octagon"] = "rbxassetid://10734907361",
	["option"] = "rbxassetid://10734907649",
	["outdent"] = "rbxassetid://10734907933",
	["package"] = "rbxassetid://10734909540",
	["package-2"] = "rbxassetid://10734908151",
	["package-check"] = "rbxassetid://10734908384",
	["package-minus"] = "rbxassetid://10734908626",
	["package-open"] = "rbxassetid://10734908793",
	["package-plus"] = "rbxassetid://10734909016",
	["package-search"] = "rbxassetid://10734909196",
	["package-x"] = "rbxassetid://10734909375",
	["paint-bucket"] = "rbxassetid://10734909847",
	["paintbrush"] = "rbxassetid://10734910187",
	["paintbrush-2"] = "rbxassetid://10734910030",
	["palette"] = "rbxassetid://10734910430",
	["palmtree"] = "rbxassetid://10734910680",
	["paperclip"] = "rbxassetid://10734910927",
	["party-popper"] = "rbxassetid://10734918735",
	["pause"] = "rbxassetid://10734919336",
	["pause-circle"] = "rbxassetid://10735024209",
	["pause-octagon"] = "rbxassetid://10734919143",
	["pen-tool"] = "rbxassetid://10734919503",
	["pencil"] = "rbxassetid://10734919691",
	["percent"] = "rbxassetid://10734919919",
	["person-standing"] = "rbxassetid://10734920149",
	["phone"] = "rbxassetid://10734921524",
	["phone-call"] = "rbxassetid://10734920305",
	["phone-forwarded"] = "rbxassetid://10734920508",
	["phone-incoming"] = "rbxassetid://10734920694",
	["phone-missed"] = "rbxassetid://10734920845",
	["phone-off"] = "rbxassetid://10734921077",
	["phone-outgoing"] = "rbxassetid://10734921288",
	["pie-chart"] = "rbxassetid://10734921727",
	["piggy-bank"] = "rbxassetid://10734921935",
	["pin"] = "rbxassetid://10734922324",
	["pin-off"] = "rbxassetid://10734922180",
	["pipette"] = "rbxassetid://10734922497",
	["pizza"] = "rbxassetid://10734922774",
	["plane"] = "rbxassetid://10734922971",
	["play"] = "rbxassetid://10734923549",
	["play-circle"] = "rbxassetid://10734923214",
	["plus"] = "rbxassetid://10734924532",
	["plus-circle"] = "rbxassetid://10734923868",
	["plus-square"] = "rbxassetid://10734924219",
	["podcast"] = "rbxassetid://10734929553",
	["pointer"] = "rbxassetid://10734929723",
	["pound-sterling"] = "rbxassetid://10734929981",
	["power"] = "rbxassetid://10734930466",
	["power-off"] = "rbxassetid://10734930257",
	["printer"] = "rbxassetid://10734930632",
	["puzzle"] = "rbxassetid://10734930886",
	["quote"] = "rbxassetid://10734931234",
	["radio"] = "rbxassetid://10734931596",
	["radio-receiver"] = "rbxassetid://10734931402",
	["rectangle-horizontal"] = "rbxassetid://10734931777",
	["rectangle-vertical"] = "rbxassetid://10734932081",
	["recycle"] = "rbxassetid://10734932295",
	["redo"] = "rbxassetid://10734932822",
	["redo-2"] = "rbxassetid://10734932586",
	["refresh-ccw"] = "rbxassetid://10734933056",
	["refresh-cw"] = "rbxassetid://10734933222",
	["refrigerator"] = "rbxassetid://10734933465",
	["regex"] = "rbxassetid://10734933655",
	["repeat"] = "rbxassetid://10734933966",
	["repeat-1"] = "rbxassetid://10734933826",
	["reply"] = "rbxassetid://10734934252",
	["reply-all"] = "rbxassetid://10734934132",
	["rewind"] = "rbxassetid://10734934347",
	["rocket"] = "rbxassetid://10734934585",
	["rocking-chair"] = "rbxassetid://10734939942",
	["rotate-3d"] = "rbxassetid://10734940107",
	["rotate-ccw"] = "rbxassetid://10734940376",
	["rotate-cw"] = "rbxassetid://10734940654",
	["rss"] = "rbxassetid://10734940825",
	["ruler"] = "rbxassetid://10734941018",
	["russian-ruble"] = "rbxassetid://10734941199",
	["sailboat"] = "rbxassetid://10734941354",
	["save"] = "rbxassetid://10734941499",
	["scale"] = "rbxassetid://10734941912",
	["scale-3d"] = "rbxassetid://10734941739",
	["scaling"] = "rbxassetid://10734942072",
	["scan"] = "rbxassetid://10734942565",
	["scan-face"] = "rbxassetid://10734942198",
	["scan-line"] = "rbxassetid://10734942351",
	["scissors"] = "rbxassetid://10734942778",
	["screen-share"] = "rbxassetid://10734943193",
	["screen-share-off"] = "rbxassetid://10734942967",
	["scroll"] = "rbxassetid://10734943448",
	["search"] = "rbxassetid://10734943674",
	["send"] = "rbxassetid://10734943902",
	["separator-horizontal"] = "rbxassetid://10734944115",
	["separator-vertical"] = "rbxassetid://10734944326",
	["server"] = "rbxassetid://10734949856",
	["server-cog"] = "rbxassetid://10734944444",
	["server-crash"] = "rbxassetid://10734944554",
	["server-off"] = "rbxassetid://10734944668",
	["settings"] = "rbxassetid://10734950309",
	["settings-2"] = "rbxassetid://10734950020",
	["share"] = "rbxassetid://10734950813",
	["share-2"] = "rbxassetid://10734950553",
	["sheet"] = "rbxassetid://10734951038",
	["shield"] = "rbxassetid://10734951847",
	["shield-alert"] = "rbxassetid://10734951173",
	["shield-check"] = "rbxassetid://10734951367",
	["shield-close"] = "rbxassetid://10734951535",
	["shield-off"] = "rbxassetid://10734951684",
	["shirt"] = "rbxassetid://10734952036",
	["shopping-bag"] = "rbxassetid://10734952273",
	["shopping-cart"] = "rbxassetid://10734952479",
	["shovel"] = "rbxassetid://10734952773",
	["shower-head"] = "rbxassetid://10734952942",
	["shrink"] = "rbxassetid://10734953073",
	["shrub"] = "rbxassetid://10734953241",
	["shuffle"] = "rbxassetid://10734953451",
	["sidebar"] = "rbxassetid://10734954301",
	["sidebar-close"] = "rbxassetid://10734953715",
	["sidebar-open"] = "rbxassetid://10734954000",
	["sigma"] = "rbxassetid://10734954538",
	["signal"] = "rbxassetid://10734961133",
	["signal-high"] = "rbxassetid://10734954807",
	["signal-low"] = "rbxassetid://10734955080",
	["signal-medium"] = "rbxassetid://10734955336",
	["signal-zero"] = "rbxassetid://10734960878",
	["siren"] = "rbxassetid://10734961284",
	["skip-back"] = "rbxassetid://10734961526",
	["skip-forward"] = "rbxassetid://10734961809",
	["skull"] = "rbxassetid://10734962068",
	["slack"] = "rbxassetid://10734962339",
	["slash"] = "rbxassetid://10734962600",
	["slice"] = "rbxassetid://10734963024",
	["sliders"] = "rbxassetid://10734963400",
	["sliders-horizontal"] = "rbxassetid://10734963191",
	["smartphone"] = "rbxassetid://10734963940",
	["smartphone-charging"] = "rbxassetid://10734963671",
	["smile"] = "rbxassetid://10734964441",
	["smile-plus"] = "rbxassetid://10734964188",
	["snowflake"] = "rbxassetid://10734964600",
	["sofa"] = "rbxassetid://10734964852",
	["sort-asc"] = "rbxassetid://10734965115",
	["sort-desc"] = "rbxassetid://10734965287",
	["speaker"] = "rbxassetid://10734965419",
	["sprout"] = "rbxassetid://10734965572",
	["square"] = "rbxassetid://10734965702",
	["star"] = "rbxassetid://10734966248",
	["star-half"] = "rbxassetid://10734965897",
	["star-off"] = "rbxassetid://10734966097",
	["stethoscope"] = "rbxassetid://10734966384",
	["sticker"] = "rbxassetid://10734972234",
	["sticky-note"] = "rbxassetid://10734972463",
	["stop-circle"] = "rbxassetid://10734972621",
	["stretch-horizontal"] = "rbxassetid://10734972862",
	["stretch-vertical"] = "rbxassetid://10734973130",
	["strikethrough"] = "rbxassetid://10734973290",
	["subscript"] = "rbxassetid://10734973457",
	["sun"] = "rbxassetid://10734974297",
	["sun-dim"] = "rbxassetid://10734973645",
	["sun-medium"] = "rbxassetid://10734973778",
	["sun-moon"] = "rbxassetid://10734973999",
	["sun-snow"] = "rbxassetid://10734974130",
	["sunrise"] = "rbxassetid://10734974522",
	["sunset"] = "rbxassetid://10734974689",
	["superscript"] = "rbxassetid://10734974850",
	["swiss-franc"] = "rbxassetid://10734975024",
	["switch-camera"] = "rbxassetid://10734975214",
	["sword"] = "rbxassetid://10734975486",
	["swords"] = "rbxassetid://10734975692",
	["syringe"] = "rbxassetid://10734975932",
	["table"] = "rbxassetid://10734976230",
	["table-2"] = "rbxassetid://10734976097",
	["tablet"] = "rbxassetid://10734976394",
	["tag"] = "rbxassetid://10734976528",
	["tags"] = "rbxassetid://10734976739",
	["target"] = "rbxassetid://10734977012",
	["tent"] = "rbxassetid://10734981750",
	["terminal"] = "rbxassetid://10734982144",
	["terminal-square"] = "rbxassetid://10734981995",
	["text-cursor"] = "rbxassetid://10734982395",
	["text-cursor-input"] = "rbxassetid://10734982297",
	["thermometer"] = "rbxassetid://10734983134",
	["thermometer-snowflake"] = "rbxassetid://10734982571",
	["thermometer-sun"] = "rbxassetid://10734982771",
	["thumbs-down"] = "rbxassetid://10734983359",
	["thumbs-up"] = "rbxassetid://10734983629",
	["ticket"] = "rbxassetid://10734983868",
	["timer"] = "rbxassetid://10734984606",
	["timer-off"] = "rbxassetid://10734984138",
	["timer-reset"] = "rbxassetid://10734984355",
	["toggle-left"] = "rbxassetid://10734984834",
	["toggle-right"] = "rbxassetid://10734985040",
	["tornado"] = "rbxassetid://10734985247",
	["toy-brick"] = "rbxassetid://10747361919",
	["train"] = "rbxassetid://10747362105",
	["trash"] = "rbxassetid://10747362393",
	["trash-2"] = "rbxassetid://10747362241",
	["tree-deciduous"] = "rbxassetid://10747362534",
	["tree-pine"] = "rbxassetid://10747362748",
	["trees"] = "rbxassetid://10747363016",
	["trending-down"] = "rbxassetid://10747363205",
	["trending-up"] = "rbxassetid://10747363465",
	["triangle"] = "rbxassetid://10747363621",
	["trophy"] = "rbxassetid://10747363809",
	["truck"] = "rbxassetid://10747364031",
	["tv"] = "rbxassetid://10747364593",
	["tv-2"] = "rbxassetid://10747364302",
	["type"] = "rbxassetid://10747364761",
	["umbrella"] = "rbxassetid://10747364971",
	["underline"] = "rbxassetid://10747365191",
	["undo"] = "rbxassetid://10747365484",
	["undo-2"] = "rbxassetid://10747365359",
	["unlink"] = "rbxassetid://10747365771",
	["unlink-2"] = "rbxassetid://10747397871",
	["unlock"] = "rbxassetid://10747366027",
	["upload"] = "rbxassetid://10747366434",
	["upload-cloud"] = "rbxassetid://10747366266",
	["usb"] = "rbxassetid://10747366606",
	["user"] = "rbxassetid://10747373176",
	["user-check"] = "rbxassetid://10747371901",
	["user-cog"] = "rbxassetid://10747372167",
	["user-minus"] = "rbxassetid://10747372346",
	["user-plus"] = "rbxassetid://10747372702",
	["user-x"] = "rbxassetid://10747372992",
	["users"] = "rbxassetid://10747373426",
	["utensils"] = "rbxassetid://10747373821",
	["utensils-crossed"] = "rbxassetid://10747373629",
	["venetian-mask"] = "rbxassetid://10747374003",
	["verified"] = "rbxassetid://10747374131",
	["vibrate"] = "rbxassetid://10747374489",
	["vibrate-off"] = "rbxassetid://10747374269",
	["video"] = "rbxassetid://10747374938",
	["video-off"] = "rbxassetid://10747374721",
	["view"] = "rbxassetid://10747375132",
	["voicemail"] = "rbxassetid://10747375281",
	["volume"] = "rbxassetid://10747376008",
	["volume-1"] = "rbxassetid://10747375450",
	["volume-2"] = "rbxassetid://10747375679",
	["volume-x"] = "rbxassetid://10747375880",
	["wallet"] = "rbxassetid://10747376205",
	["wand"] = "rbxassetid://10747376565",
	["wand-2"] = "rbxassetid://10747376349",
	["watch"] = "rbxassetid://10747376722",
	["waves"] = "rbxassetid://10747376931",
	["webcam"] = "rbxassetid://10747381992",
	["wifi"] = "rbxassetid://10747382504",
	["wifi-off"] = "rbxassetid://10747382268",
	["wind"] = "rbxassetid://10747382750",
	["wrap-text"] = "rbxassetid://10747383065",
	["wrench"] = "rbxassetid://10747383470",
	["x"] = "rbxassetid://10747384394",
	["x-circle"] = "rbxassetid://10747383819",
	["x-octagon"] = "rbxassetid://10747384037",
	["x-square"] = "rbxassetid://10747384217",
	["zoom-in"] = "rbxassetid://10747384552",
	["zoom-out"] = "rbxassetid://10747384679",
}

local DownloadedIcons = {}

local function IsImage(data)
	return type(data) == "string"
		and (string.sub(data, 1, 8) == "\137PNG\r\n\26\n" or string.sub(data, 1, 3) == "\255\216\255")
end

local function DownloadIcon(url)
	if DownloadedIcons[url] then
		return DownloadedIcons[url]
	end
	if not getcustomasset or not writefile then
		return nil
	end
	local folder = Solace.Folder .. "/Icons"
	EnsureFolder(Solace.Folder)
	EnsureFolder(folder)
	local FileName = string.sub((string.gsub(string.gsub(url, "^https?://", ""), "[^%w]", "_")), -80)
	local extension = string.find(string.lower(url), "%.jpe?g") and ".jpg" or ".png"
	local path = folder .. "/" .. FileName .. extension
	if not IsImage(ReadFile(path)) then
		local ok, data = pcall(function()
			return game:HttpGet(url)
		end)
		if not ok or not IsImage(data) or not WriteFile(path, data) then
			return nil
		end
	end
	local ok, asset = pcall(getcustomasset, path)
	if ok and type(asset) == "string" and asset ~= "" then
		DownloadedIcons[url] = asset
		return asset
	end
	return nil
end

local function GetIcon(IconInput)
	if type(IconInput) ~= "string" or IconInput == "" then
		return nil
	end
	if string.find(IconInput, "^https?://") then
		return DownloadIcon(IconInput)
	end
	if string.find(IconInput, "rbxassetid://", 1, true) then
		return IconInput
	end
	local ResolvedIcon = Icons[IconInput]
	if ResolvedIcon then
		return ResolvedIcon
	end
	return IconInput
end

Solace.Font = Font.fromName("BuilderSans", Enum.FontWeight.Medium)
Solace.BoldFont = Font.fromName("BuilderSans", Enum.FontWeight.Bold)

Solace.Sliders = {}
Solace.DraggingSlider = nil

Solace.Notifications = {}
Solace.NotificationCount = 0

Solace.ElementTransparency = 0.58
Solace.ElementColor = Color3.fromRGB(48, 48, 48)
Solace.TabColor = Color3.fromRGB(48, 48, 48)
Solace.TabTransparency = 0.58
Solace.BackgroundColor = Color3.fromRGB(24, 24, 24)
Solace.Accent = Color3.fromRGB(0, 120, 212)
Solace.Transparency = 0.1
Solace.Scale = 0.85

local function DarkenColor(color)
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, s, v * 0.4)
end

Solace.IgnoreList = {}

Solace.Configs = {}
Solace.ActiveConfig = ""
Solace.Folder = "Solace"
Solace.ConfigVersion = 2
Solace.StartupEnabled = false
Solace.StartupConfig = ""
Solace.HideIdentity = false

Solace.SavedElements = {}
Solace.Options = {}
Solace.Gui = nil

local function GetElementId(config)
	if not config then
		return nil
	end
	local id = config.Id
	if id == nil or id == "" then
		return nil
	end
	return tostring(id)
end

Solace.BackgroundImage = nil
Solace.Background = {
	Image = "",
	Transparency = 0,
}

Solace.SavedSize = {
	Width = nil,
	Height = nil,
}

Solace.DefaultSize = {
	Width = 620,
	Height = 395,
}

function Solace.Ignore(names)
	for _, name in ipairs(names) do
		Solace.IgnoreList[name] = true
	end
end

function Solace.SetFont(FontConfig)
	local function ResolveFont(value, weight)
		if typeof(value) == "Font" then
			return value
		elseif type(value) == "string" then
			if string.find(value, "^rbxassetid://") or string.find(value, "^rbxasset://") then
				local ok, result = pcall(Font.new, value, weight)
				return ok and result or nil
			end
			for _, suffix in ipairs({
				"ExtraLight",
				"SemiBold",
				"ExtraBold",
				"Regular",
				"Medium",
				"Light",
				"Heavy",
				"Thin",
				"Bold",
			}) do
				local family = string.match(value, "^(.+)" .. suffix .. "$")
				if family then
					value = family
					weight = Enum.FontWeight[suffix]
					break
				end
			end
			local ok, result = pcall(Font.fromName, value, weight)
			if ok then
				return result
			else
				print("SetFont: Font family '" .. value .. "' not found, keeping previous font")
				return nil
			end
		end
		return nil
	end

	if type(FontConfig) == "table" then
		if FontConfig.Regular then
			local resolved = ResolveFont(FontConfig.Regular, Enum.FontWeight.Medium)
			if resolved then
				Solace.Font = resolved
			end
		end
		if FontConfig.Bold then
			local resolved = ResolveFont(FontConfig.Bold, Enum.FontWeight.Bold)
			if resolved then
				Solace.BoldFont = resolved
			end
		end
	elseif type(FontConfig) == "string" or typeof(FontConfig) == "Font" then
		local ResolvedRegular = ResolveFont(FontConfig, Enum.FontWeight.Medium)
		local ResolvedBold = ResolveFont(FontConfig, Enum.FontWeight.Bold)
		if ResolvedRegular then
			Solace.Font = ResolvedRegular
		end
		if ResolvedBold then
			Solace.BoldFont = ResolvedBold
		end
	else
		print("SetFont: Invalid font configuration. Use a string, a Font datatype, or a table with Regular/Bold keys")
	end
end

function Solace.Instance(class, props)
	local inst = Instance.new(class)
	if inst:IsA("GuiBase") then
		inst.AutoLocalize = false
	end
	local parent = nil
	for k, v in pairs(props or {}) do
		if k == "Parent" then
			parent = v
		else
			inst[k] = v
		end
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

function Solace.TrackSlider(element)
	table.insert(Solace.Sliders, element)
end

function Solace.ClampSize(width, height)
	local MinWidth = 400
	local MinHeight = 300
	local MaxWidth = 800
	local MaxHeight = 400
	width = math.clamp(width, MinWidth, MaxWidth)
	height = math.clamp(height, MinHeight, MaxHeight)
	return width, height
end

local function WriteJson(FileName, data)
	EnsureFolder(Solace.Folder)
	return WriteFile(Solace.Folder .. "/" .. FileName .. ".json", HttpService:JSONEncode(data))
end

local function ReadJson(FileName)
	local json = ReadFile(Solace.Folder .. "/" .. FileName .. ".json")
	if not json then
		return nil
	end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, json)
	if ok and type(data) == "table" then
		return data
	end
	return nil
end

function Solace.SaveSize()
	return WriteJson("resize", {
		Width = Solace.SavedSize.Width,
		Height = Solace.SavedSize.Height,
	})
end

function Solace.LoadSize()
	local data = ReadJson("resize")
	if data then
		Solace.SavedSize.Width, Solace.SavedSize.Height = Solace.ClampSize(
			tonumber(data.Width) or Solace.DefaultSize.Width,
			tonumber(data.Height) or Solace.DefaultSize.Height
		)
	end
end

function Solace.SaveStartup()
	return WriteJson("autoload", {
		Enabled = Solace.StartupEnabled,
		ConfigName = Solace.StartupConfig,
	})
end

function Solace.LoadStartup()
	local data = ReadJson("autoload")
	if not data then
		return
	end
	Solace.StartupEnabled = data.Enabled == true
	Solace.StartupConfig = data.ConfigName or ""
	if
		Solace.StartupEnabled
		and Solace.StartupConfig ~= ""
		and not ReadFile(Solace.Folder .. "/" .. Solace.StartupConfig .. ".json")
	then
		Solace.StartupConfig = ""
		Solace.StartupEnabled = false
		Solace.SaveStartup()
	end
end

function Solace.SavePrivacy()
	return WriteJson("privacy", { Enabled = Solace.HideIdentity })
end

function Solace.LoadPrivacy()
	local data = ReadJson("privacy")
	if data then
		Solace.HideIdentity = data.Enabled == true
	end
end

function Solace.SaveScale()
	return WriteJson("uiscale", { Scale = Solace.Scale })
end

function Solace.LoadScale()
	local data = ReadJson("uiscale")
	if data then
		Solace.Scale = math.clamp(tonumber(data.Scale) or 0.85, 0.75, 1.25)
	end
end

local SettingsFiles = {
	autoload = true,
	privacy = true,
	resize = true,
	uitransparency = true,
	uiscale = true,
}

function Solace.SaveConfig(name)
	if not name or name == "" then
		return false, "Config name cannot be empty"
	end
	if #name < 3 then
		return false, "Config name must be at least 3 characters"
	end
	if name:match("[^%w%s_-]") then
		return false,
			"Config name contains invalid characters. Use only letters, numbers, spaces, underscores and hyphens"
	end

	local ConfigData = {
		Elements = {},
		ConfigName = name,
		SchemaVersion = Solace.ConfigVersion,
		SaveTime = os.time(),
	}

	for _, ElementData in ipairs(Solace.SavedElements) do
		local element = ElementData.Element
		local value = ElementData.GetValue()
		if value ~= nil and not Solace.IgnoreList[element.Name] then
			table.insert(ConfigData.Elements, {
				Type = element.Type,
				Name = element.Name,
				TabName = ElementData.TabName,
				ElementId = element.Id,
				Value = value,
			})
		end
	end

	if not WriteJson(name, ConfigData) then
		return false, "Error saving configuration"
	end
	Solace.RefreshConfigs()
	return true
end

function Solace.LoadConfig(name)
	if not name or name == "" then
		return false, "Config name cannot be empty"
	end

	local ConfigData = ReadJson(name)
	if not ConfigData or type(ConfigData.Elements) ~= "table" then
		return false, "Configuration file not found or invalid"
	end
	if (tonumber(ConfigData.SchemaVersion) or 1) > Solace.ConfigVersion then
		return false, "Configuration schema is newer than this UI"
	end

	for _, ElementInfo in ipairs(ConfigData.Elements) do
		for _, ElementData in ipairs(Solace.SavedElements) do
			local element = ElementData.Element
			local MatchesElement
			if ElementInfo.ElementId ~= nil and ElementInfo.ElementId ~= "" and element.Id ~= nil then
				MatchesElement = tostring(element.Id) == tostring(ElementInfo.ElementId)
			else
				MatchesElement = element.Type == ElementInfo.Type
					and element.Name == ElementInfo.Name
					and ElementData.TabName == ElementInfo.TabName
			end
			if MatchesElement and not ElementData.IsAutoLoadInput then
				pcall(ElementData.SetValue, ElementInfo.Value)
			end
		end
	end

	Solace.ActiveConfig = name
	return true
end

function Solace.DeleteConfig(name)
	if not name or name == "" then
		return false, "Config name cannot be empty"
	end
	if not DeleteFile(Solace.Folder .. "/" .. name .. ".json") then
		return false, "Error deleting configuration"
	end
	Solace.RefreshConfigs()
	return true
end

function Solace.RefreshConfigs()
	Solace.Configs = {}
	for _, file in ipairs(ListFiles(Solace.Folder)) do
		local SavedName = string.match(file, "([^/\\]+)%.json$")
		if SavedName and not SettingsFiles[SavedName] then
			table.insert(Solace.Configs, SavedName)
		end
	end
	return true, Solace.Configs
end

function Solace.Callback(Function, ...)
	if not Function then
		return
	end
	if IsDestroyed then
		return
	end

	local success, ErrorMessage = pcall(Function, ...)

	if not success then
		local ErrorText = "Unknown error occurred"
		if ErrorMessage then
			if type(ErrorMessage) == "string" then
				local _, i = ErrorMessage:find(":%d+:")
				if not i then
					ErrorText = ErrorMessage
				else
					ErrorText = ErrorMessage:sub(i + 1)
				end
			elseif type(ErrorMessage) == "table" and ErrorMessage.message then
				ErrorText = tostring(ErrorMessage.message)
			else
				ErrorText = tostring(ErrorMessage)
			end
		end
		print("Callback error:", ErrorText)
		Solace.Notify({
			Title = "Callback Error",
			Content = ErrorText,
			Duration = 5,
		})
	end
end

function Solace.LayoutNotifications()
	local spacing = 10
	local StartOffset = 10

	for i, NotificationData in ipairs(Solace.Notifications) do
		if NotificationData.Frame and NotificationData.Frame.Parent then
			local YOffset = StartOffset

			for j = 1, i - 1 do
				if
					Solace.Notifications[j]
					and Solace.Notifications[j].Frame
					and Solace.Notifications[j].Frame.Parent
				then
					YOffset = YOffset + Solace.Notifications[j].Frame.Size.Y.Offset + spacing
				end
			end

			local TargetPosition = UDim2.new(
				1,
				-NotificationData.Frame.Size.X.Offset - 15,
				1,
				-YOffset - NotificationData.Frame.Size.Y.Offset
			)
			local Info = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

			local tween = TweenService:Create(NotificationData.Frame, Info, {
				Position = TargetPosition,
			})

			TrackTween(tween)
			tween:Play()
		end
	end
end

function Solace.RemoveNotification(NotificationId)
	for i, NotificationData in ipairs(Solace.Notifications) do
		if NotificationData.Id == NotificationId then
			table.remove(Solace.Notifications, i)
			break
		end
	end
	Solace.LayoutNotifications()
end

local function GetGuiParent()
	if RunService:IsStudio() then
		return LocalPlayer:FindFirstChild("PlayerGui") or LocalPlayer.PlayerGui
	elseif gethui then
		return gethui()
	elseif CoreGui then
		return CoreGui
	end
	return LocalPlayer:FindFirstChild("PlayerGui") or LocalPlayer.PlayerGui
end

local function GetRequest()
	return request or http_request or (syn and syn.request) or (fluxus and fluxus.request)
end

local function sha256(value)
	local CryptLibrary = crypt or (syn and syn.crypt)
	if CryptLibrary and CryptLibrary.hash then
		local ok, result = pcall(CryptLibrary.hash, tostring(value), "sha256")
		if ok and type(result) == "string" and string.match(result, "^%x+$") and #result == 64 then
			return string.lower(result)
		end
	end
	local bit = bit32
	if not bit then
		return tostring(value)
	end
	local constants = {
		0x428a2f98,
		0x71374491,
		0xb5c0fbcf,
		0xe9b5dba5,
		0x3956c25b,
		0x59f111f1,
		0x923f82a4,
		0xab1c5ed5,
		0xd807aa98,
		0x12835b01,
		0x243185be,
		0x550c7dc3,
		0x72be5d74,
		0x80deb1fe,
		0x9bdc06a7,
		0xc19bf174,
		0xe49b69c1,
		0xefbe4786,
		0x0fc19dc6,
		0x240ca1cc,
		0x2de92c6f,
		0x4a7484aa,
		0x5cb0a9dc,
		0x76f988da,
		0x983e5152,
		0xa831c66d,
		0xb00327c8,
		0xbf597fc7,
		0xc6e00bf3,
		0xd5a79147,
		0x06ca6351,
		0x14292967,
		0x27b70a85,
		0x2e1b2138,
		0x4d2c6dfc,
		0x53380d13,
		0x650a7354,
		0x766a0abb,
		0x81c2c92e,
		0x92722c85,
		0xa2bfe8a1,
		0xa81a664b,
		0xc24b8b70,
		0xc76c51a3,
		0xd192e819,
		0xd6990624,
		0xf40e3585,
		0x106aa070,
		0x19a4c116,
		0x1e376c08,
		0x2748774c,
		0x34b0bcb5,
		0x391c0cb3,
		0x4ed8aa4a,
		0x5b9cca4f,
		0x682e6ff3,
		0x748f82ee,
		0x78a5636f,
		0x84c87814,
		0x8cc70208,
		0x90befffa,
		0xa4506ceb,
		0xbef9a3f7,
		0xc67178f2,
	}
	local words = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 }
	local data = tostring(value) .. string.char(128)
	while (#data + 8) % 64 ~= 0 do
		data ..= string.char(0)
	end
	local length = #tostring(value) * 8
	for shift = 56, 0, -8 do
		data ..= string.char(bit.band(bit.rshift(length, shift), 255))
	end
	for offset = 1, #data, 64 do
		local schedule = {}
		for index = 0, 15 do
			local position = offset + index * 4
			schedule[index] = bit.bor(
				bit.lshift(string.byte(data, position), 24),
				bit.lshift(string.byte(data, position + 1), 16),
				bit.lshift(string.byte(data, position + 2), 8),
				string.byte(data, position + 3)
			)
		end
		for index = 16, 63 do
			local a = schedule[index - 15]
			local b = schedule[index - 2]
			local s0 = bit.bxor(bit.rrotate(a, 7), bit.rrotate(a, 18), bit.rshift(a, 3))
			local s1 = bit.bxor(bit.rrotate(b, 17), bit.rrotate(b, 19), bit.rshift(b, 10))
			schedule[index] = (schedule[index - 16] + s0 + schedule[index - 7] + s1) % 4294967296
		end
		local a, b, c, d, e, f, g, h = table.unpack(words)
		for index = 0, 63 do
			local s1 = bit.bxor(bit.rrotate(e, 6), bit.rrotate(e, 11), bit.rrotate(e, 25))
			local choose = bit.bxor(bit.band(e, f), bit.band(bit.bnot(e), g))
			local temp1 = (h + s1 + choose + constants[index + 1] + schedule[index]) % 4294967296
			local s0 = bit.bxor(bit.rrotate(a, 2), bit.rrotate(a, 13), bit.rrotate(a, 22))
			local majority = bit.bxor(bit.band(a, b), bit.band(a, c), bit.band(b, c))
			local temp2 = (s0 + majority) % 4294967296
			h, g, f, e, d, c, b, a = g, f, e, (d + temp1) % 4294967296, c, b, a, (temp1 + temp2) % 4294967296
		end
		words[1] = (words[1] + a) % 4294967296
		words[2] = (words[2] + b) % 4294967296
		words[3] = (words[3] + c) % 4294967296
		words[4] = (words[4] + d) % 4294967296
		words[5] = (words[5] + e) % 4294967296
		words[6] = (words[6] + f) % 4294967296
		words[7] = (words[7] + g) % 4294967296
		words[8] = (words[8] + h) % 4294967296
	end
	return string.format("%08x%08x%08x%08x%08x%08x%08x%08x", table.unpack(words))
end

local function HttpRequest(options)
	local RequestFunction = GetRequest()
	if not RequestFunction then
		return nil, "This executor does not support HTTP requests."
	end
	local ok, response = pcall(RequestFunction, options)
	if not ok or type(response) ~= "table" then
		return nil, "Could not connect to the key service."
	end
	local body = response.Body or response.body or ""
	local decoded = nil
	if body ~= "" then
		local DecodeOk, result = pcall(HttpService.JSONDecode, HttpService, body)
		if DecodeOk then
			decoded = result
		end
	end
	return { Status = response.StatusCode or response.status_code, Body = body, Data = decoded }, nil
end

local function GetDeviceId()
	if gethwid then
		local ok, hwid = pcall(gethwid)
		if ok and hwid and hwid ~= "" then
			return tostring(hwid)
		end
	end
	local ok, ClientId = pcall(function()
		return game:GetService("RbxAnalyticsService"):GetClientId()
	end)
	if ok and ClientId and ClientId ~= "" then
		return ClientId
	end
	return tostring(LocalPlayer.UserId)
end

local function CopyText(link)
	if not setclipboard then
		return false, link
	end
	return (pcall(setclipboard, link)), link
end

local function CreatePlatoboostProvider(provider)
	local Service = tostring(ApplyAliases(provider).ServiceId or "")
	local secret = tostring(provider.Secret or "")
	local identifier = sha256(tostring(provider.Identifier or LocalPlayer.UserId))
	local host = provider.Host or "https://api.platoboost.app"
	local CachedLink = nil
	local CachedAt = 0
	local busy = false
	local function nonce()
		local result = ""
		for _ = 1, 16 do
			result ..= string.char(math.random(97, 122))
		end
		return result
	end
	local function integrity(data, value)
		return not secret or secret == "" or data == sha256(value)
	end
	local function GetLink()
		if CachedLink and CachedAt + 600 > os.time() then
			return true, CachedLink
		end
		local response, ErrorMessage = HttpRequest({
			Url = host .. "/public/start",
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json" },
			Body = HttpService:JSONEncode({ service = Service, identifier = identifier }),
		})
		if not response then
			return false, ErrorMessage
		end
		if response.Status == 200 and response.Data and response.Data.success and response.Data.data then
			CachedLink = response.Data.data.url
			CachedAt = os.time()
			return true, CachedLink
		end
		return false,
			response.Status == 429 and "The service rate-limited the requests. Please wait a few seconds."
				or (response.Data and response.Data.message)
				or "Could not generate the key link."
	end
	local function verify(key)
		if busy then
			return false, "Please wait for the previous validation to finish."
		end
		busy = true
		local CurrentNonce = nonce()
		local url = host
			.. "/public/whitelist/"
			.. Service
			.. "?identifier="
			.. identifier
			.. "&key="
			.. HttpService:UrlEncode(key)
			.. "&nonce="
			.. CurrentNonce
		local response, ErrorMessage = HttpRequest({ Url = url, Method = "GET" })
		busy = false
		if not response then
			return false, ErrorMessage
		end
		if response.Status ~= 200 or not response.Data or not response.Data.success then
			return false, response.Data and response.Data.message or "Invalid response from the key service."
		end
		local data = response.Data.data or {}
		if data.valid and integrity(data.hash, "true-" .. CurrentNonce .. "-" .. secret) then
			return true, "Key validated."
		end
		if not data.valid and string.sub(key, 1, 4) == "KEY_" then
			local RedeemNonce = nonce()
			local RedeemResponse, RedeemError = HttpRequest({
				Url = host .. "/public/redeem/" .. Service,
				Method = "POST",
				Headers = { ["Content-Type"] = "application/json" },
				Body = HttpService:JSONEncode({ identifier = identifier, key = key, nonce = RedeemNonce }),
			})
			if
				RedeemResponse
				and RedeemResponse.Status == 200
				and RedeemResponse.Data
				and RedeemResponse.Data.success
				and RedeemResponse.Data.data
				and RedeemResponse.Data.data.valid
				and integrity(RedeemResponse.Data.data.hash, "true-" .. RedeemNonce .. "-" .. secret)
			then
				return true, "Key redeemed and validated."
			end
			return false,
				RedeemError
					or (RedeemResponse and RedeemResponse.Data and RedeemResponse.Data.message)
					or "Could not redeem this key."
		end
		return false, "Invalid key."
	end
	return {
		Verify = verify,
		Copy = function()
			local success, link = GetLink()
			if not success then
				return false
			end
			return CopyText(link)
		end,
	}
end

local function CreatePandaProvider(provider)
	local Service = HttpService:UrlEncode(tostring(ApplyAliases(provider).ServiceId or ""))
	local hwid = HttpService:UrlEncode(tostring(provider.Identifier or GetDeviceId()))
	local host = provider.Host or "https://pandadevelopment.net"
	return {
		Verify = function(key)
			local response, ErrorMessage = HttpRequest({
				Url = host
					.. "/v2_validation?key="
					.. HttpService:UrlEncode(key)
					.. "&service="
					.. Service
					.. "&hwid="
					.. hwid,
				Method = "GET",
			})
			if not response then
				return false, ErrorMessage
			end
			local data = response.Data
			if type(data) ~= "table" then
				return false, "Invalid response from the key service."
			end
			if data.V2_Authentication == "success" then
				return true, "Key validated."
			end
			return false, data.reason or data.message or "Invalid key."
		end,
		Copy = function()
			local response = HttpRequest({
				Url = host .. "/getkey?service=" .. Service .. "&hwid=" .. hwid,
				Method = "GET",
			})
			local link = response and response.Status == 200 and string.match(response.Body, "https?://%S+")
			if not link then
				return false
			end
			return CopyText(link)
		end,
	}
end

local LuarmorLibrary = nil

local function CreateLuarmorProvider(provider)
	local ScriptId = tostring(provider.ScriptId or "")
	return {
		Verify = function(key)
			if not LuarmorLibrary then
				local ok, library = pcall(function()
					return loadstring(game:HttpGet("https://sdkapi-public.luarmor.net/library.lua"))()
				end)
				if not ok or type(library) ~= "table" then
					return false, "Could not load the Luarmor library."
				end
				LuarmorLibrary = library
			end
			LuarmorLibrary.script_id = ScriptId
			local ok, result = pcall(LuarmorLibrary.check_key, key)
			if not ok or type(result) ~= "table" then
				return false, "Could not connect to the key service."
			end
			if result.code == "KEY_VALID" then
				getgenv().script_key = key
				return true, result.message or "Key validated."
			end
			return false, result.message or "Invalid key."
		end,
	}
end

local ProviderBuilders = {
	platoboost = CreatePlatoboostProvider,
	panda = CreatePandaProvider,
	pandadevelopment = CreatePandaProvider,
	luarmor = CreateLuarmorProvider,
}

local function BuildProviders(KeyConfig)
	KeyConfig = ApplyAliases(KeyConfig)
	local entries = KeyConfig.Providers or {}
	if KeyConfig.Provider then
		entries = { KeyConfig.Provider }
	end
	if entries.Type then
		entries = { entries }
	end
	local providers = {}
	for index, provider in ipairs(entries) do
		if type(provider) == "table" then
			local ProviderType = string.lower(tostring(provider.Type or ""))
			local resolved = nil
			if ProviderBuilders[ProviderType] then
				resolved = ProviderBuilders[ProviderType](provider)
				resolved.Name = provider.Name or tostring(provider.Type)
			elseif type(provider.Verify) == "function" then
				resolved = {
					Verify = provider.Verify,
					Copy = provider.Copy,
					Name = provider.Name or (provider.Type and tostring(provider.Type)) or ("Provider " .. index),
				}
			end
			if resolved then
				resolved.URL = provider.URL
				resolved.Icon = provider.Icon
				table.insert(providers, resolved)
			end
		end
	end
	return providers
end

local SaturationImage = "rbxassetid://4155801252"
local CheckerImage = "rbxassetid://14204231522"

local function ParseColor(value)
	if typeof(value) == "Color3" then
		return value
	end
	if type(value) == "string" then
		local ok, color = pcall(Color3.fromHex, (string.gsub(value, "#", "")))
		if ok and typeof(color) == "Color3" then
			return color
		end
		return nil
	end
	if type(value) == "table" then
		if value.Color ~= nil then
			return ParseColor(value.Color)
		end
		if tonumber(value.R) and tonumber(value.G) and tonumber(value.B) then
			return Color3.fromRGB(tonumber(value.R), tonumber(value.G), tonumber(value.B))
		end
	end
	return nil
end

local function CreateSpring(InitialValue, OnStep)
	local motor = { Value = InitialValue, Velocity = 0 }
	local target = InitialValue
	local frequency = 4
	local DampingRatio = 1
	local connection = nil

	local function stop()
		if connection then
			connection:Disconnect()
			connection = nil
		end
	end

	local function step(DeltaTime)
		local angular = frequency * 2 * math.pi
		local offset = motor.Value - target
		local velocity = motor.Velocity
		local decay = math.exp(-DampingRatio * angular * DeltaTime)
		local NewPosition, NewVelocity
		if DampingRatio == 1 then
			NewPosition = (offset * (1 + angular * DeltaTime) + velocity * DeltaTime) * decay + target
			NewVelocity = (velocity * (1 - angular * DeltaTime) - offset * (angular * angular * DeltaTime)) * decay
		else
			local c = math.sqrt(1 - DampingRatio * DampingRatio)
			local i = math.cos(angular * c * DeltaTime)
			local j = math.sin(angular * c * DeltaTime)
			local z = j / c
			local y = j / (angular * c)
			NewPosition = (offset * (i + DampingRatio * z) + velocity * y) * decay + target
			NewVelocity = (velocity * (i - z * DampingRatio) - offset * (z * angular)) * decay
		end
		return NewPosition, NewVelocity
	end

	function motor.SetGoal(goal, GoalFrequency, GoalDamping)
		if goal ~= goal or goal == math.huge or goal == -math.huge then
			return
		end
		target = goal
		frequency = GoalFrequency or 4
		DampingRatio = math.clamp(GoalDamping or 1, 0.05, 1)
		if connection then
			return
		end
		connection = RunService.RenderStepped:Connect(function(DeltaTime)
			if IsDestroyed then
				stop()
				return
			end
			local position, velocity = step(DeltaTime)
			if position ~= position or velocity ~= velocity then
				position, velocity = target, 0
			end
			local complete = math.abs(velocity) < 0.001 and math.abs(position - target) < 0.001
			motor.Value = complete and target or position
			motor.Velocity = velocity
			OnStep(motor.Value)
			if complete then
				stop()
			end
		end)
	end

	function motor.SetInstant(value)
		stop()
		target = value
		motor.Value = value
		motor.Velocity = 0
		OnStep(value)
	end

	return motor
end

local function CreateSelector(parent, x, selected, ZIndex)
	local bar = Solace.Instance("Frame", {
		Parent = parent,
		BackgroundColor3 = Solace.Accent,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, x, 0.5, 0),
		Size = UDim2.new(0, 4, 0, 6),
		ZIndex = ZIndex,
	})
	Solace.Instance("UICorner", { Parent = bar, CornerRadius = UDim.new(0, 2) })
	local SizeMotor = CreateSpring(6, function(value)
		bar.Size = UDim2.new(0, 4, 0, value)
	end)
	local TransparencyMotor = CreateSpring(1, function(value)
		bar.BackgroundTransparency = value
	end)
	local SelectorBar = { Instance = bar }
	function SelectorBar.Set(IsSelected)
		SizeMotor.SetGoal(IsSelected and 14 or 6, 5, 0.45)
		TransparencyMotor.SetGoal(IsSelected and 0 or 1, 8)
	end
	function SelectorBar.Reset()
		SizeMotor.SetInstant(6)
		TransparencyMotor.SetInstant(1)
	end
	if selected then
		SelectorBar.Set(true)
	end
	return SelectorBar
end

local function AnimateOpen(frame)
	local FinalSize = frame.Size
	local ClipsDescendants = frame.ClipsDescendants
	frame:SetAttribute("Opening", true)
	frame.ClipsDescendants = true
	frame.Size = UDim2.new(FinalSize.X.Scale, FinalSize.X.Offset, 0, 100)

	local SizeTween = TweenService:Create(
		frame,
		TweenInfo.new(0.8, Enum.EasingStyle.Linear, Enum.EasingDirection.Out),
		{ Size = FinalSize }
	)
	TrackTween(SizeTween)
	SizeTween:Play()
	SizeTween.Completed:Once(function()
		frame.ClipsDescendants = ClipsDescendants
		frame:SetAttribute("Opening", nil)
	end)
end

function Solace.RunKeySystem(KeyConfig)
	if type(KeyConfig) ~= "table" or KeyConfig.Enabled == false then
		return true
	end
	KeyConfig = ApplyAliases(KeyConfig)
	local providers = BuildProviders(KeyConfig)
	local SavedFolder = KeyConfig.Folder or Solace.Folder .. "/Keys"
	EnsureFolder(Solace.Folder)
	EnsureFolder(SavedFolder)
	local KeyPath = SavedFolder .. "/" .. tostring(LocalPlayer.UserId) .. ".key"
	local SelectedProvider = 1
	local function ActiveProviders()
		if #providers > 1 and providers[SelectedProvider] then
			return { providers[SelectedProvider] }
		end
		return providers
	end
	local function validate(key, candidates)
		candidates = candidates or providers
		key = tostring(key or "")
		if key == "" then
			return false, "Enter a key to continue."
		end
		if type(KeyConfig.KeyValidator) == "function" then
			local ok, valid, message = pcall(KeyConfig.KeyValidator, key)
			if not ok then
				return false, tostring(valid)
			end
			return valid == true, message or (valid == true and "Key validated." or "Invalid key.")
		end
		if #candidates > 0 then
			local LastMessage = "Invalid key."
			for _, provider in ipairs(candidates) do
				local ok, valid, message = pcall(provider.Verify, key)
				if ok and valid then
					return true, message or "Key validated."
				end
				LastMessage = ok and (message or LastMessage) or tostring(valid)
			end
			return false, LastMessage
		end
		local configured = KeyConfig.Key
		if type(configured) == "table" then
			for _, value in ipairs(configured) do
				if tostring(value) == key then
					return true, "Key validated."
				end
			end
		elseif configured ~= nil and tostring(configured) == key then
			return true, "Key validated."
		else
			return false, "No validation method has been configured."
		end
		return false, "Invalid key."
	end
	if KeyConfig.SaveKey then
		local SavedKey = ReadFile(KeyPath)
		if SavedKey then
			local valid = validate(SavedKey)
			if valid then
				return true
			end
			DeleteFile(KeyPath)
		end
	end
	local parent = GetGuiParent()
	local KeyGui = Solace.Instance("ScreenGui", {
		Name = "KeySystem",
		Parent = parent,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Global,
	})
	local KeyTitle = KeyConfig.Title
	if KeyTitle == nil then
		KeyTitle = "Key System"
	end
	local HasProviderChoice = #providers > 1
	local panel = Solace.Instance("Frame", {
		Parent = KeyGui,
		Size = UDim2.new(0, 410, 0, HasProviderChoice and 250 or 210),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Solace.BackgroundColor,
		BackgroundTransparency = Solace.Transparency,
		BorderSizePixel = 0,
		Active = true,
	})
	Solace.Instance("UICorner", { Parent = panel, CornerRadius = UDim.new(0, 16) })
	Solace.Instance("UIPadding", {
		Parent = panel,
		PaddingTop = UDim.new(0, 16),
		PaddingBottom = UDim.new(0, 16),
		PaddingLeft = UDim.new(0, 22),
		PaddingRight = UDim.new(0, 22),
	})
	Solace.Instance("UIListLayout", {
		Parent = panel,
		Padding = UDim.new(0, 8),
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	})
	Solace.Instance("TextLabel", {
		Parent = panel,
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundTransparency = 1,
		FontFace = Solace.BoldFont,
		Text = tostring(KeyTitle),
		TextColor3 = Color3.fromRGB(255, 255, 255),
		TextSize = 21,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 1,
	})
	Solace.Instance("TextLabel", {
		Parent = panel,
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundTransparency = 1,
		FontFace = Solace.Font,
		Text = KeyConfig.Description or "Enter your key to continue.",
		TextColor3 = Color3.fromRGB(185, 185, 185),
		TextSize = 14,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 2,
	})
	local InputFrame = Solace.Instance("Frame", {
		Parent = panel,
		BackgroundColor3 = Solace.ElementColor,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 32),
		ZIndex = 3,
		LayoutOrder = 5,
	})
	Solace.Instance("UICorner", {
		Parent = InputFrame,
		CornerRadius = UDim.new(0, 8),
	})
	local InputAccent = Solace.Instance("Frame", {
		Parent = InputFrame,
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -8, 0, 2),
		Position = UDim2.new(0, 4, 1, -4),
		ZIndex = 4,
	})
	Solace.Instance("UIGradient", {
		Parent = InputAccent,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, DarkenColor(Solace.Accent)),
			ColorSequenceKeypoint.new(0.5, Solace.Accent),
			ColorSequenceKeypoint.new(1, DarkenColor(Solace.Accent)),
		}),
	})
	Solace.Instance("ImageLabel", {
		Parent = InputFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 20, 0, 20),
		Position = UDim2.new(0, 8, 0.5, -10),
		Image = Icons["key"],
		ImageColor3 = Color3.fromRGB(255, 255, 255),
		ZIndex = 5,
	})
	local input = Solace.Instance("TextBox", {
		Parent = InputFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -42, 1, -6),
		Position = UDim2.new(0, 34, 0, 3),
		FontFace = Solace.Font,
		Text = "",
		PlaceholderText = "Enter your key",
		PlaceholderColor3 = Color3.fromRGB(160, 160, 160),
		TextColor3 = Color3.fromRGB(255, 255, 255),
		TextSize = 12,
		TextScaled = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		ClipsDescendants = true,
		ZIndex = 4,
	})
	local status = Solace.Instance("TextLabel", {
		Parent = panel,
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
		FontFace = Solace.Font,
		Text = "",
		TextColor3 = Color3.fromRGB(255, 130, 130),
		TextSize = 13,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 6,
	})
	local actions = Solace.Instance(
		"Frame",
		{ Parent = panel, Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = 7 }
	)
	local GetButton = Solace.Instance("TextButton", {
		Parent = actions,
		Size = UDim2.new(0.48, 0, 1, 0),
		BackgroundColor3 = Solace.Accent,
		BackgroundTransparency = 0.14,
		BorderSizePixel = 0,
		FontFace = Solace.Font,
		Text = "Get Key",
		TextColor3 = Color3.fromRGB(240, 240, 240),
		TextSize = 14,
		AutoButtonColor = false,
	})
	local submit = Solace.Instance("TextButton", {
		Parent = actions,
		Size = UDim2.new(0.48, 0, 1, 0),
		Position = UDim2.new(0.52, 0, 0, 0),
		BackgroundColor3 = Solace.Accent,
		BackgroundTransparency = 0.14,
		BorderSizePixel = 0,
		FontFace = Solace.Font,
		Text = "Validate",
		TextColor3 = Color3.fromRGB(240, 240, 240),
		TextSize = 14,
		AutoButtonColor = false,
	})
	Solace.Instance("UICorner", { Parent = GetButton, CornerRadius = UDim.new(0, 7) })
	Solace.Instance("UICorner", { Parent = submit, CornerRadius = UDim.new(0, 7) })
	local accepted = false
	local validating = false
	if HasProviderChoice then
		local function ProviderIcon(provider)
			if type(provider.Icon) == "string" and string.find(provider.Icon, "%w$") then
				return GetIcon(provider.Icon)
			end
			return nil
		end

		local selector = Solace.Instance("TextButton", {
			Parent = panel,
			Size = UDim2.new(1, 0, 0, 32),
			BackgroundColor3 = Solace.ElementColor,
			BackgroundTransparency = 0.55,
			BorderSizePixel = 0,
			Text = "",
			AutoButtonColor = false,
			LayoutOrder = 3,
			ZIndex = 3,
		})
		Solace.Instance("UICorner", { Parent = selector, CornerRadius = UDim.new(0, 8) })
		local SelectorIcon = Solace.Instance("ImageLabel", {
			Parent = selector,
			Size = UDim2.new(0, 20, 0, 20),
			Position = UDim2.new(0, 8, 0.5, -10),
			BackgroundTransparency = 1,
			ScaleType = Enum.ScaleType.Fit,
			ZIndex = 4,
		})
		local SelectorText = Solace.Instance("TextLabel", {
			Parent = selector,
			Size = UDim2.new(1, -60, 1, 0),
			BackgroundTransparency = 1,
			FontFace = Solace.Font,
			TextColor3 = Color3.fromRGB(240, 240, 240),
			TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 4,
		})
		local SelectorArrow = Solace.Instance("ImageLabel", {
			Parent = selector,
			Size = UDim2.new(0, 16, 0, 16),
			Position = UDim2.new(1, -24, 0.5, -8),
			BackgroundTransparency = 1,
			Image = "rbxassetid://10709791437",
			ImageColor3 = Color3.fromRGB(180, 180, 180),
			ZIndex = 4,
		})

		local RowHeight = 32
		local list = Solace.Instance("ScrollingFrame", {
			Parent = panel,
			Size = UDim2.new(1, 0, 0, 112),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollBarThickness = 0,
			Visible = false,
			LayoutOrder = 4,
			ZIndex = 3,
		})
		Solace.Instance("UIListLayout", {
			Parent = list,
			Padding = UDim.new(0, 4),
			SortOrder = Enum.SortOrder.LayoutOrder,
		})

		local rows = {}
		local IsListOpen = false
		local Info = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

		local function SetListOpen(open)
			IsListOpen = open
			TweenService:Create(SelectorArrow, Info, { Rotation = open and 90 or 0 }):Play()
			InputFrame.Visible = not open
			status.Visible = not open
			actions.Visible = not open
			list.Visible = open
			if open then
				list.CanvasPosition = Vector2.zero
				for index, row in ipairs(rows) do
					row.Bar.Reset()
					row.Bar.Set(index == SelectedProvider)
					row.Label.TextTransparency = 1
					TweenService:Create(
						row.Label,
						TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, 0, false, index * 0.03),
						{ TextTransparency = 0 }
					):Play()
				end
			end
		end

		local function RefreshProviders()
			local provider = providers[SelectedProvider]
			local icon = ProviderIcon(provider)
			SelectorIcon.Image = icon or ""
			SelectorIcon.Visible = icon ~= nil
			SelectorText.Position = UDim2.new(0, icon and 34 or 10, 0, 0)
			SelectorText.Text = tostring(provider.Name)
			for index, row in ipairs(rows) do
				local selected = index == SelectedProvider
				row.Bar.Set(selected)
				TweenService:Create(row.Label, Info, {
					TextColor3 = selected and Color3.fromRGB(240, 240, 240) or Color3.fromRGB(185, 185, 185),
				}):Play()
			end
		end

		for index, provider in ipairs(providers) do
			local icon = ProviderIcon(provider)
			local row = Solace.Instance("TextButton", {
				Parent = list,
				Size = UDim2.new(1, 0, 0, RowHeight),
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = 0.55,
				BorderSizePixel = 0,
				Text = "",
				AutoButtonColor = false,
				LayoutOrder = index,
				ZIndex = 4,
			})
			Solace.Instance("UICorner", { Parent = row, CornerRadius = UDim.new(0, 8) })
			if icon then
				Solace.Instance("ImageLabel", {
					Parent = row,
					Size = UDim2.new(0, 20, 0, 20),
					Position = UDim2.new(0, 8, 0.5, -10),
					BackgroundTransparency = 1,
					Image = icon,
					ScaleType = Enum.ScaleType.Fit,
					ZIndex = 5,
				})
			end
			local label = Solace.Instance("TextLabel", {
				Parent = row,
				Size = UDim2.new(1, icon and -42 or -18, 1, 0),
				Position = UDim2.new(0, icon and 34 or 10, 0, 0),
				BackgroundTransparency = 1,
				FontFace = Solace.Font,
				Text = tostring(provider.Name),
				TextColor3 = Color3.fromRGB(185, 185, 185),
				TextSize = 13,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 5,
			})
			rows[index] = { Button = row, Label = label, Bar = CreateSelector(row, 0, index == SelectedProvider, 5) }
			TrackConnection(row.MouseButton1Click:Connect(function()
				if validating then
					return
				end
				if SelectedProvider ~= index then
					SelectedProvider = index
					status.Text = ""
					RefreshProviders()
				end
				task.delay(0.3, function()
					if IsListOpen then
						SetListOpen(false)
					end
				end)
			end))
		end

		TrackConnection(selector.MouseButton1Click:Connect(function()
			if validating then
				return
			end
			SetListOpen(not IsListOpen)
		end))
		RefreshProviders()
	end

	local IsDraggingKey = false
	local DragStartKey = nil
	local StartPosKey = nil
	local DragConnections = {}
	local function TrackDrag(c)
		table.insert(DragConnections, c)
		return TrackConnection(c)
	end
	TrackDrag(panel.InputBegan:Connect(function(input)
		if
			not panel:GetAttribute("Opening")
			and (
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			IsDraggingKey = true
			DragStartKey = input.Position
			StartPosKey = panel.Position
		end
	end))
	TrackDrag(UserInputService.InputChanged:Connect(function(input)
		if
			IsDraggingKey
			and (
				input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			local delta = input.Position - DragStartKey
			panel.Position = UDim2.new(
				StartPosKey.X.Scale,
				StartPosKey.X.Offset + delta.X,
				StartPosKey.Y.Scale,
				StartPosKey.Y.Offset + delta.Y
			)
		end
	end))
	TrackDrag(UserInputService.InputEnded:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			IsDraggingKey = false
		end
	end))
	TrackConnection(GetButton.MouseButton1Click:Connect(function()
		local copied = false
		for _, provider in ipairs(ActiveProviders()) do
			if provider.Copy then
				local ok, result = pcall(provider.Copy)
				copied = ok and result == true
			end
			if not copied and provider.URL then
				copied = CopyText(provider.URL)
			end
			if copied then
				break
			end
		end
		if not copied and KeyConfig.URL then
			copied = CopyText(KeyConfig.URL)
		end
		if copied then
			status.TextColor3 = Color3.fromRGB(140, 220, 160)
			status.Text = "Key link copied to clipboard."
		else
			status.TextColor3 = Color3.fromRGB(255, 130, 130)
			status.Text = "No key link has been configured."
		end
	end))
	TrackConnection(submit.MouseButton1Click:Connect(function()
		if validating then
			return
		end
		validating = true
		status.TextColor3 = Color3.fromRGB(185, 185, 185)
		status.Text = "Validating..."
		local valid, message = validate(input.Text, ActiveProviders())
		if valid then
			accepted = true
			if KeyConfig.SaveKey then
				WriteFile(KeyPath, tostring(input.Text))
			end
			status.TextColor3 = Color3.fromRGB(140, 220, 160)
			status.Text = message or "Key validated."
		else
			status.TextColor3 = Color3.fromRGB(255, 130, 130)
			status.Text = message or "Invalid key."
		end
		validating = false
	end))
	AnimateOpen(panel)
	while KeyGui.Parent and not accepted and not IsDestroyed do
		task.wait(0.05)
	end
	for _, c in ipairs(DragConnections) do
		if c and c.Connected then
			c:Disconnect()
		end
	end
	if KeyGui and KeyGui.Parent then
		KeyGui:Destroy()
	end
	return accepted
end

function Solace.Notify(config)
	config = type(config) == "table" and config or {}
	local parent = GetGuiParent()
	Solace.NotificationCount = Solace.NotificationCount + 1
	local NotificationId = Solace.NotificationCount

	local NotificationHolder = Solace.Instance("ScreenGui", {
		Name = "Notification",
		Parent = parent,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
	})

	local TitleText = config.Name or config.Title or "Notification"
	local ContentText = config.Description or config.Content or "Content"

	local NotificationWidth = 240
	local NotificationHeight = 76

	local Notification = Solace.Instance("Frame", {
		Parent = NotificationHolder,
		BackgroundColor3 = Solace.BackgroundColor:Lerp(Color3.new(1, 1, 1), 0.04),
		BackgroundTransparency = Solace.Transparency,
		BorderSizePixel = 0,
		Size = UDim2.new(0, NotificationWidth, 0, NotificationHeight),
		Position = UDim2.new(1, NotificationWidth + 20, 1, -NotificationHeight - 10),
		ZIndex = 100,
	})

	local TargetPosition = UDim2.new(1, -NotificationWidth - 15, 1, -NotificationHeight - 10)
	local EntryInfo = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local EntryTween = TweenService:Create(Notification, EntryInfo, {
		Position = TargetPosition,
	})
	TrackTween(EntryTween)
	EntryTween:Play()

	Solace.Instance("UICorner", {
		Parent = Notification,
		CornerRadius = UDim.new(0, 16),
	})

	Solace.Instance("TextLabel", {
		Parent = Notification,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -24, 0, 18),
		Position = UDim2.new(0, 12, 0, 11),
		FontFace = Solace.Font,
		Text = TitleText,
		TextColor3 = Color3.fromRGB(255, 255, 255),
		TextSize = 14,
		TextWrapped = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 101,
	})

	Solace.Instance("TextLabel", {
		Parent = Notification,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -24, 0, 30),
		Position = UDim2.new(0, 12, 0, 31),
		FontFace = Solace.Font,
		Text = ContentText,
		TextColor3 = Color3.fromRGB(160, 160, 160),
		TextSize = 13,
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 101,
	})

	local ProgressBar = Solace.Instance("Frame", {
		Parent = Notification,
		BackgroundColor3 = Solace.ElementColor,
		BackgroundTransparency = Solace.ElementTransparency,
		Size = UDim2.new(1, -24, 0, 3),
		Position = UDim2.new(0, 12, 0, NotificationHeight - 10),
		ZIndex = 101,
		BorderSizePixel = 0,
	})

	Solace.Instance("UICorner", {
		Parent = ProgressBar,
		CornerRadius = UDim.new(1, 0),
	})

	local ProgressFill = Solace.Instance("Frame", {
		Parent = ProgressBar,
		BackgroundColor3 = Solace.Accent,
		Size = UDim2.new(0, 0, 1, 0),
		ZIndex = 101,
		BorderSizePixel = 0,
	})

	Solace.Instance("UICorner", {
		Parent = ProgressFill,
		CornerRadius = UDim.new(1, 0),
	})

	table.insert(Solace.Notifications, {
		Id = NotificationId,
		Frame = Notification,
		Holder = NotificationHolder,
	})

	Solace.LayoutNotifications()

	local function CloseNotification()
		if not IsDestroyed then
			local ExitInfo = TweenInfo.new(0.16, Enum.EasingStyle.Sine, Enum.EasingDirection.In)
			local ExitTween = TweenService:Create(Notification, ExitInfo, {
				Position = UDim2.new(
					1,
					NotificationWidth + 20,
					Notification.Position.Y.Scale,
					Notification.Position.Y.Offset
				),
			})
			TrackTween(ExitTween)
			ExitTween:Play()

			Solace.RemoveNotification(NotificationId)

			task.wait(0.5)
			if NotificationHolder and NotificationHolder.Parent then
				NotificationHolder:Destroy()
			end
		end
	end

	if config.Duration then
		local ProgressInfo = TweenInfo.new(config.Duration, Enum.EasingStyle.Linear, Enum.EasingDirection.In)
		local ProgressTween = TweenService:Create(ProgressFill, ProgressInfo, {
			Size = UDim2.new(1, 0, 1, 0),
		})
		TrackTween(ProgressTween)
		ProgressTween:Play()

		task.delay(config.Duration, function()
			CloseNotification()
		end)
	end
end

function Solace.Destroy()
	if IsDestroyed then
		return
	end
	IsDestroyed = true
	if getgenv().Solace == Solace then
		getgenv().Solace = nil
	end

	Solace.SaveSize()
	Solace.SaveScale()
	for _, c in ipairs(TrackedConnections) do
		if c and c.Connected then
			c:Disconnect()
		end
	end
	for t in pairs(TrackedTweens) do
		t:Cancel()
	end
	TrackedConnections = {}
	table.clear(TrackedTweens)

	for _, NotificationData in ipairs(Solace.Notifications) do
		if NotificationData.Holder and NotificationData.Holder.Parent then
			NotificationData.Holder:Destroy()
		end
	end

	Solace.Notifications = {}
	Solace.Sliders = {}
	Solace.SavedElements = {}
	Solace.Options = {}
	if Solace.Gui and Solace.Gui.Parent then
		Solace.Gui:Destroy()
	end
	Solace.Gui = nil
end

function Solace.Create(config)
	config = ApplyAliases(config)
	IsDestroyed = false

	if config.ConfigFolder then
		Solace.Folder = config.ConfigFolder
	end
	if config.Font then
		Solace.SetFont(config.Font)
	end

	if config.Background then
		if config.Background.Image then
			Solace.Background.Image = tostring(config.Background.Image)
		end
		if config.Background.Transparency ~= nil then
			Solace.Background.Transparency = math.clamp(config.Background.Transparency, 0, 1)
		end
	end

	if config.AccentColor ~= nil then
		if typeof(config.AccentColor) == "Color3" then
			Solace.Accent = config.AccentColor
		else
			print("Create: AccentColor must be a Color3, keeping previous accent color")
		end
	end

	Solace.LoadStartup()
	Solace.LoadPrivacy()
	Solace.LoadSize()
	Solace.LoadScale()

	local KeyAuthorized = Solace.RunKeySystem(config.KeySystem)
	if not KeyAuthorized then
		Solace.Destroy()
		return nil
	end

	local parent = GetGuiParent()
	local ProtectGui = protectgui or (syn and syn.protect_gui) or function() end

	local SolaceUI = Solace.Instance("ScreenGui", {
		Name = "Solace",
		Parent = nil,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
	})
	Solace.Gui = SolaceUI

	local CanProtect = getrawmetatable ~= nil
		and setreadonly ~= nil
		and newcclosure ~= nil
		and getnamecallmethod ~= nil
		and checkcaller ~= nil

	if CanProtect then
		local mt = getrawmetatable(game)
		local old = mt.__namecall
		setreadonly(mt, false)
		mt.__namecall = newcclosure(function(self, ...)
			local method = getnamecallmethod()
			if self == SolaceUI and (method == "Destroy" or method == "destroy") then
				if not checkcaller() then
					return
				end
			end
			return old(self, ...)
		end)
		setreadonly(mt, true)
	end

	local SavedWidth = Solace.SavedSize.Width or Solace.DefaultSize.Width
	local SavedHeight = Solace.SavedSize.Height or Solace.DefaultSize.Height

	local UiSize = UDim2.new(0, SavedWidth, 0, SavedHeight)

	local Main = Solace.Instance("Frame", {
		Parent = SolaceUI,
		BackgroundColor3 = Solace.BackgroundColor,
		BorderColor3 = Color3.fromRGB(55, 55, 55),
		BackgroundTransparency = Solace.Transparency,
		BorderSizePixel = 0,
		Size = UiSize,
		Position = UDim2.new(0.5, 0, 0.5, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Active = true,
		ZIndex = 1,
	})
	Main.Name = "Window"

	Solace.Instance("UICorner", {
		Parent = Main,
		CornerRadius = UDim.new(0, 16),
	})

	local MainUIScale = Solace.Instance("UIScale", {
		Parent = Main,
		Scale = Solace.Scale,
	})

	if Solace.Background.Image and Solace.Background.Image ~= "" then
		Solace.BackgroundImage = Solace.Instance("ImageLabel", {
			Parent = Main,
			Image = Solace.Background.Image,
			ImageTransparency = Solace.Background.Transparency,
			Size = UDim2.new(1, 0, 1, 0),
			Position = UDim2.new(0, 0, 0, 0),
			BackgroundTransparency = 1,
			ZIndex = 1,
			ScaleType = Enum.ScaleType.Crop,
			ImageColor3 = Color3.fromRGB(255, 255, 255),
			ClipsDescendants = false,
		})
		Solace.Instance("UICorner", {
			Parent = Solace.BackgroundImage,
			CornerRadius = UDim.new(0, 16),
		})
	end

	local IsDraggingMain = false
	local DragStartMain = nil
	local StartPosMain = nil

	task.defer(function()
		ProtectGui(SolaceUI)
		SolaceUI.Parent = parent
		AnimateOpen(Main)
	end)

	local ResizeHandle = Solace.Instance("ImageButton", {
		Parent = Main,
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 26, 0, 26),
		Position = UDim2.new(1, 0, 1, 0),
		AnchorPoint = Vector2.new(1, 1),
		Image = "",
		ZIndex = 100,
		AutoButtonColor = false,
	})

	local IsResizing = false
	local StartSize = UiSize
	local StartPos = Vector2.zero

	TrackConnection(ResizeHandle.InputBegan:Connect(function(input)
		if
			not Main:GetAttribute("Opening")
			and (
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			IsResizing = true
			StartSize = Main.Size
			StartPos = Vector2.new(input.Position.X, input.Position.Y)
			local EndConnection
			EndConnection = TrackConnection(input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					IsResizing = false
					Solace.SaveSize()
					if EndConnection and EndConnection.Connected then
						EndConnection:Disconnect()
					end
				end
			end))
		end
	end))

	TrackConnection(UserInputService.InputChanged:Connect(function(input)
		if
			IsResizing
			and (
				input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			if Solace.DraggingSlider then
				return
			end
			local CurrentPos = Vector2.new(input.Position.X, input.Position.Y)
			local delta = (CurrentPos - StartPos) / MainUIScale.Scale

			local NewWidth, NewHeight = Solace.ClampSize(StartSize.X.Offset + delta.X, StartSize.Y.Offset + delta.Y)

			Main.Size = UDim2.new(0, NewWidth, 0, NewHeight)

			Solace.SavedSize.Width = NewWidth
			Solace.SavedSize.Height = NewHeight
		end
	end))

	local function MakeDraggable(frame)
		TrackConnection(frame.InputBegan:Connect(function(input)
			if
				not Main:GetAttribute("Opening")
				and (
					input.UserInputType == Enum.UserInputType.MouseButton1
					or input.UserInputType == Enum.UserInputType.Touch
				)
			then
				IsDraggingMain = true
				DragStartMain = input.Position
				StartPosMain = Main.Position
			end
		end))
	end

	local TopBar = Solace.Instance("Frame", {
		Parent = Main,
		BackgroundColor3 = Solace.BackgroundColor,
		BackgroundTransparency = 1,
		BorderColor3 = Color3.fromRGB(55, 55, 55),
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 30),
		ZIndex = 2,
		Active = true,
	})
	TopBar.Name = "TopBar"

	Solace.Instance("UICorner", {
		Parent = TopBar,
		CornerRadius = UDim.new(0, 16),
	})

	MakeDraggable(TopBar)

	TrackConnection(UserInputService.InputChanged:Connect(function(input)
		if
			IsDraggingMain
			and (
				input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			local delta = input.Position - DragStartMain
			Main.Position = UDim2.new(
				StartPosMain.X.Scale,
				StartPosMain.X.Offset + delta.X,
				StartPosMain.Y.Scale,
				StartPosMain.Y.Offset + delta.Y
			)
		end
	end))

	TrackConnection(UserInputService.InputEnded:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			if IsDraggingMain then
				IsDraggingMain = false
			end
		end
	end))

	Solace.Instance("Frame", {
		Parent = Main,
		BackgroundColor3 = Color3.fromRGB(38, 38, 38),
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1),
		Position = UDim2.new(0, 0, 0, 30),
		ZIndex = 2,
	})

	local TitleOffset = 12

	local TitleRow = Solace.Instance("Frame", {
		Parent = TopBar,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, TitleOffset, 0, 0),
		Size = UDim2.new(1, -TitleOffset, 1, 0),
		ZIndex = 2,
	})

	Solace.Instance("UIListLayout", {
		Parent = TitleRow,
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	})

	Solace.Instance("TextLabel", {
		Parent = TitleRow,
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 0, 1, 0),
		FontFace = Solace.Font,
		Text = config.Name or config.Title or "Solace UI",
		TextColor3 = Color3.fromRGB(255, 255, 255),
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutomaticSize = Enum.AutomaticSize.X,
		ZIndex = 2,
	})

	if config.Subtitle then
		Solace.Instance("TextLabel", {
			Parent = TitleRow,
			BackgroundTransparency = 1,
			Size = UDim2.new(0, 0, 1, 0),
			FontFace = Solace.Font,
			Text = config.Subtitle,
			TextColor3 = Color3.fromRGB(140, 140, 140),
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Center,
			AutomaticSize = Enum.AutomaticSize.X,
			TextWrapped = false,
			ZIndex = 2,
		})
	end

	local TabsBar = Solace.Instance("Frame", {
		Parent = Main,
		BackgroundColor3 = Solace.BackgroundColor,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 30),
		Size = UDim2.new(0, config.TabWidth or 130, 1, -30),
		ZIndex = 2,
		BorderSizePixel = 0,
		BorderColor3 = Color3.fromRGB(55, 55, 55),
		Active = true,
	})
	TabsBar.Name = "Sidebar"
	MakeDraggable(TabsBar)

	local ProfileFrame = Solace.Instance("Frame", {
		Parent = TabsBar,
		BackgroundColor3 = Solace.ElementColor,
		BackgroundTransparency = Solace.ElementTransparency,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 50),
		Position = UDim2.new(0, 6, 1, -58),
		ZIndex = 3,
	})
	ProfileFrame.Name = "Profile"

	Solace.Instance("UICorner", {
		Parent = ProfileFrame,
		CornerRadius = UDim.new(0, 16),
	})

	local ProfileImage = Solace.Instance("ImageLabel", {
		Parent = ProfileFrame,
		BackgroundColor3 = Color3.fromRGB(70, 70, 70),
		BackgroundTransparency = 0,
		Size = UDim2.new(0, 32, 0, 32),
		Position = UDim2.new(0, 10, 0.5, -16),
		Image = select(
			2,
			pcall(function()
				return Players:GetUserThumbnailAsync(
					LocalPlayer.UserId,
					Enum.ThumbnailType.HeadShot,
					Enum.ThumbnailSize.Size48x48
				)
			end)
		) or "",
		ImageColor3 = Color3.fromRGB(255, 255, 255),
		ImageTransparency = 0,
		ZIndex = 4,
	})

	Solace.Instance("UICorner", {
		Parent = ProfileImage,
		CornerRadius = UDim.new(1, 0),
	})

	local DisplayNameLabel = Solace.Instance("TextLabel", {
		Parent = ProfileFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -52, 0, 16),
		Position = UDim2.new(0, 50, 0, 10),
		FontFace = Solace.Font,
		Text = Solace.HideIdentity and "Anonymous" or LocalPlayer.DisplayName,
		TextColor3 = Color3.fromRGB(240, 240, 240),
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})

	local UsernameLabel = Solace.Instance("TextLabel", {
		Parent = ProfileFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -52, 0, 14),
		Position = UDim2.new(0, 50, 0, 26),
		FontFace = Solace.Font,
		Text = Solace.HideIdentity and "@Anonymous" or ("@" .. LocalPlayer.Name),
		TextColor3 = Color3.fromRGB(140, 140, 140),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})

	local function UpdateProfile()
		if Solace.HideIdentity then
			DisplayNameLabel.Text = "Anonymous"
			UsernameLabel.Text = "@Anonymous"
		else
			DisplayNameLabel.Text = LocalPlayer.DisplayName
			UsernameLabel.Text = "@" .. LocalPlayer.Name
		end
	end

	local TabHolder = Solace.Instance("ScrollingFrame", {
		Parent = TabsBar,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 44),
		Size = UDim2.new(1, 0, 1, -109),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 0,
		ScrollBarImageTransparency = 1,
		ZIndex = 2,
		BorderSizePixel = 1,
		BorderColor3 = Color3.fromRGB(55, 55, 55),
		ScrollingEnabled = true,
	})
	TabHolder.Name = "Tabs"

	Solace.Instance("UIListLayout", {
		Parent = TabHolder,
		Padding = UDim.new(0, 5),
		HorizontalAlignment = Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Top,
		SortOrder = Enum.SortOrder.LayoutOrder,
	})

	Solace.Instance("UIPadding", {
		Parent = TabHolder,
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 8),
		PaddingTop = UDim.new(0, 8),
	})

	local SelectorClip = Solace.Instance("Frame", {
		Parent = TabsBar,
		BackgroundTransparency = 1,
		Position = TabHolder.Position,
		Size = TabHolder.Size,
		ClipsDescendants = true,
		ZIndex = 3,
	})

	local TabSelector = Solace.Instance("Frame", {
		Parent = SelectorClip,
		BackgroundColor3 = Solace.Accent,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.new(0, 4, 0, 0),
		Position = UDim2.new(0, 4, 0, 18),
		ZIndex = 3,
	})
	TabSelector.Name = "Selector"

	Solace.Instance("UICorner", {
		Parent = TabSelector,
		CornerRadius = UDim.new(0, 2),
	})

	local SearchFrame = Solace.Instance("Frame", {
		Parent = TabsBar,
		BackgroundColor3 = Solace.ElementColor,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -16, 0, 28),
		Position = UDim2.new(0, 8, 0, 8),
		ZIndex = 3,
	})
	SearchFrame.Name = "Search"

	Solace.Instance("UICorner", {
		Parent = SearchFrame,
		CornerRadius = UDim.new(0, 8),
	})

	local SearchAccent = Solace.Instance("Frame", {
		Parent = SearchFrame,
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -8, 0, 2),
		Position = UDim2.new(0, 4, 1, -4),
		ZIndex = 4,
	})

	Solace.Instance("UIGradient", {
		Parent = SearchAccent,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, DarkenColor(Solace.Accent)),
			ColorSequenceKeypoint.new(0.5, Solace.Accent),
			ColorSequenceKeypoint.new(1, DarkenColor(Solace.Accent)),
		}),
	})

	Solace.Instance("ImageLabel", {
		Parent = SearchFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 14, 0, 14),
		Position = UDim2.new(0, 6, 0.5, -7),
		Image = Icons["search"],
		ImageColor3 = Color3.fromRGB(160, 160, 160),
		ZIndex = 5,
	})

	local SearchBox = Solace.Instance("TextBox", {
		Parent = SearchFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -30, 1, -6),
		Position = UDim2.new(0, 26, 0, 3),
		FontFace = Solace.Font,
		Text = "",
		PlaceholderText = "Search",
		PlaceholderColor3 = Color3.fromRGB(160, 160, 160),
		TextColor3 = Color3.fromRGB(255, 255, 255),
		TextSize = 12,
		TextScaled = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		ClipsDescendants = true,
		ZIndex = 4,
	})

	local Window = {}
	local Tabs = {}
	local CurrentTab = nil
	local TabOrder = 0
	local DefaultTab = nil
	local TabScroll = {}
	local DropdownScroll = {}

	local function GetTabOffset()
		local tab = CurrentTab and Tabs[CurrentTab]
		if not tab then
			return 0
		end
		return (tab.Button.AbsolutePosition.Y - SelectorClip.AbsolutePosition.Y) / MainUIScale.Scale
	end

	local StretchSpring = CreateSpring(0, function(value)
		TabSelector.Size = UDim2.new(0, 4, 0, value)
	end)

	local LastSelectorY = 0
	local LastSelectorTime = 0
	local SelectorSpring = CreateSpring(0, function(value)
		local tab = CurrentTab and Tabs[CurrentTab]
		local x = 4
		if tab then
			x = (tab.Button.AbsolutePosition.X - SelectorClip.AbsolutePosition.X) / MainUIScale.Scale + 4
		end
		TabSelector.Position = UDim2.new(0, x, 0, value + 18)
		local now = tick()
		local DeltaTime = math.max(now - LastSelectorTime, 1 / 240)
		StretchSpring.SetGoal((math.abs(value - LastSelectorY) / (DeltaTime * 60)) + 16)
		LastSelectorY = value
		LastSelectorTime = now
	end)

	local function SnapSelector()
		LastSelectorY = GetTabOffset() + 16
		LastSelectorTime = 0
		SelectorSpring.SetInstant(GetTabOffset())
	end

	TrackConnection(TabHolder:GetPropertyChangedSignal("CanvasPosition"):Connect(SnapSelector))
	TrackConnection(MainUIScale:GetPropertyChangedSignal("Scale"):Connect(SnapSelector))

	local function SearchTab(query)
		if not CurrentTab or not Tabs[CurrentTab] then
			return
		end
		local LowerQuery = string.lower(query)
		local elements = Tabs[CurrentTab].Elements

		for _, CloseDropdown in ipairs(Tabs[CurrentTab].DropdownClosers or {}) do
			CloseDropdown()
		end

		if LowerQuery == "" then
			for _, element in ipairs(elements) do
				if element.Instance and element.Instance.Parent then
					element.Instance.Visible = true
				end
			end
			return
		end

		local visibility = {}
		for i, element in ipairs(elements) do
			if element.Type == "Section" then
				visibility[i] = false
			else
				visibility[i] = string.find(string.lower(tostring(element.Name or "")), LowerQuery, 1, true) ~= nil
			end
		end

		for i, element in ipairs(elements) do
			if element.Type == "Section" then
				local SectionMatches = string.find(string.lower(tostring(element.Name or "")), LowerQuery, 1, true)
					~= nil
				if SectionMatches then
					visibility[i] = true
					for j = i + 1, #elements do
						if elements[j].Type == "Section" then
							break
						end
						visibility[j] = true
					end
				else
					local HasVisibleChild = false
					for j = i + 1, #elements do
						if elements[j].Type == "Section" then
							break
						end
						if visibility[j] then
							HasVisibleChild = true
							break
						end
					end
					visibility[i] = HasVisibleChild
				end
			end
		end

		for i, element in ipairs(elements) do
			if element.Instance and element.Instance.Parent then
				element.Instance.Visible = visibility[i]
			end
		end
	end

	TrackConnection(SearchBox:GetPropertyChangedSignal("Text"):Connect(function()
		SearchTab(SearchBox.Text)
	end))

	TrackConnection(SearchBox.InputBegan:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			SearchBox:CaptureFocus()
		end
	end))

	local Content = Solace.Instance("Frame", {
		Parent = Main,
		BackgroundColor3 = Solace.BackgroundColor,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, config.TabWidth or 130, 0, 30),
		Size = UDim2.new(1, -(config.TabWidth or 130), 1, -30),
		ClipsDescendants = true,
		ZIndex = 1,
		BorderSizePixel = 1,
		BorderColor3 = Color3.fromRGB(55, 55, 55),
	})
	Content.Name = "Content"

	TrackConnection(UserInputService.InputBegan:Connect(function(input, GameProcessed)
		if GameProcessed or UserInputService:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == Enum.KeyCode.LeftAlt then
			SolaceUI.Enabled = not SolaceUI.Enabled
		end
	end))

	local function RefreshSliders(TabIndex)
		if Tabs[TabIndex] and Tabs[TabIndex].Elements then
			for _, ElementData in ipairs(Tabs[TabIndex].Elements) do
				if ElementData.Type == "Slider" then
					local slider = ElementData.Instance
					local FillFrame = slider:FindFirstChild("Track") and slider.Track:FindFirstChild("Fill")
					local knob = slider:FindFirstChild("Track") and slider.Track:FindFirstChild("Thumb")

					if FillFrame and knob then
						local CurrentValue = slider:GetAttribute("Value")
						local min = slider:GetAttribute("Min")
						local max = slider:GetAttribute("Max")
						local TargetPos = max ~= min and (CurrentValue - min) / (max - min) or 0

						FillFrame.Size = UDim2.new(TargetPos, 0, 1, 0)
						knob.Position = UDim2.new(TargetPos, 0, 0.5, 0)
					end
				end
			end
		end
	end

	function Window.Tab(config)
		config = ApplyAliases(config)
		TabOrder = TabOrder + 1
		local TabIndex = TabOrder

		local SectionText = config.Section
		if SectionText and SectionText ~= "" then
			local SectionFrame = Solace.Instance("Frame", {
				Parent = TabHolder,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 20),
				ZIndex = 2,
				LayoutOrder = TabIndex * 2 - 1,
			})

			Solace.Instance("TextLabel", {
				Parent = SectionFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -5, 1, 0),
				Position = UDim2.new(0, 5, 0, 0),
				FontFace = Solace.BoldFont,
				Text = SectionText,
				TextColor3 = Color3.fromRGB(110, 110, 110),
				TextSize = 11,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Center,
				ZIndex = 3,
			})
		end

		local TabBtn = Solace.Instance("TextButton", {
			Parent = TabHolder,
			BackgroundColor3 = Solace.ElementColor,
			BackgroundTransparency = 1,
			BorderColor3 = Color3.fromRGB(55, 55, 55),
			BorderSizePixel = 0,
			Size = UDim2.new(1, 8, 0, 36),
			Text = "",
			ZIndex = 2,
			AutoButtonColor = false,
			LayoutOrder = TabIndex * 2,
		})

		Solace.Instance("UICorner", {
			Parent = TabBtn,
			CornerRadius = UDim.new(0, 9),
		})

		local TabIcon
		if config.Icon then
			local ResolvedIcon = GetIcon(config.Icon)
			if ResolvedIcon then
				TabIcon = Solace.Instance("ImageLabel", {
					Parent = TabBtn,
					BackgroundTransparency = 1,
					Size = UDim2.new(0, 16, 0, 16),
					Position = UDim2.new(0, 14, 0.5, -8),
					Image = ResolvedIcon,
					ImageColor3 = Color3.fromRGB(180, 180, 180),
					ImageTransparency = 0.35,
					ZIndex = 2,
				})
			end
		end

		local TextOffset = TabIcon and 39 or 20

		local TabText = Solace.Instance("TextLabel", {
			Parent = TabBtn,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -(TextOffset + 20), 1, 0),
			Position = UDim2.new(0, TextOffset, 0, 0),
			FontFace = Solace.Font,
			Text = tostring(config.Name or ""),
			TextColor3 = Color3.fromRGB(130, 130, 130),
			TextSize = 15,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 2,
		})

		local TabContent = Solace.Instance("Frame", {
			Parent = Content,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 1, 0),
			Visible = false,
			ZIndex = 1,
			BorderSizePixel = 1,
			BorderColor3 = Color3.fromRGB(55, 55, 55),
		})

		local ContainerWrapper = Solace.Instance("Frame", {
			Parent = TabContent,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -16, 1, -16),
			Position = UDim2.new(0, 12, 0, 8),
			ZIndex = 1,
			BorderSizePixel = 0,
			BorderColor3 = Color3.fromRGB(55, 55, 55),
		})

		local Container = Solace.Instance("ScrollingFrame", {
			Parent = ContainerWrapper,
			BackgroundColor3 = Solace.BackgroundColor,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 1, 0),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollBarThickness = 0,
			ScrollBarImageTransparency = 1,
			ZIndex = 1,
			BorderSizePixel = 0,
			BorderColor3 = Color3.fromRGB(55, 55, 55),
			ScrollingEnabled = true,
			CanvasPosition = Vector2.zero,
		})

		Solace.Instance("UIListLayout", {
			Parent = Container,
			Padding = UDim.new(0, 2),
			HorizontalAlignment = Enum.HorizontalAlignment.Left,
			VerticalAlignment = Enum.VerticalAlignment.Top,
			SortOrder = Enum.SortOrder.LayoutOrder,
		})

		Solace.Instance("UIPadding", {
			Parent = Container,
			PaddingLeft = UDim.new(0, 2),
			PaddingTop = UDim.new(0, 2),
		})

		local ScrollConnection = nil

		local function SaveScroll(TabIdx, container)
			if TabIdx and container then
				TabScroll[TabIdx] = container.CanvasPosition
			end
		end

		local HoverTween = nil

		local function SelectTab()
			if CurrentTab == TabIndex then
				return
			end

			local ShrinkInfo = TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			local SlideInfo = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
			local SlideDirection = (CurrentTab and TabIndex < CurrentTab) and -1 or 1
			local HadPreviousTab = CurrentTab ~= nil and Tabs[CurrentTab] ~= nil
			local SlideTravel = Content.AbsoluteSize.Y / MainUIScale.Scale
			if SlideTravel <= 0 then
				SlideTravel = 300
			end

			if CurrentTab and Tabs[CurrentTab] then
				local OldTab = Tabs[CurrentTab]
				SaveScroll(CurrentTab, OldTab.Container)

				if ScrollConnection then
					ScrollConnection:Disconnect()
					ScrollConnection = nil
				end

				local OldIndex = CurrentTab
				if OldTab.SlideTween then
					OldTab.SlideTween:Cancel()
				end
				local OutTween = TweenService:Create(OldTab.ContainerWrapper, SlideInfo, {
					Position = UDim2.new(0, 12, 0, 8 - SlideDirection * SlideTravel),
				})
				OldTab.SlideTween = OutTween
				TrackTween(OutTween)
				OutTween:Play()
				OutTween.Completed:Once(function(state)
					if state == Enum.PlaybackState.Completed and CurrentTab ~= OldIndex then
						OldTab.Content.Visible = false
						OldTab.ContainerWrapper.Visible = false
					end
				end)

				OldTab.Text.TextColor3 = Color3.fromRGB(130, 130, 130)
				OldTab.Button.BackgroundColor3 = Solace.ElementColor
				OldTab.Button.BackgroundTransparency = 1

				if OldTab.Icon then
					local tween = TweenService:Create(OldTab.Icon, ShrinkInfo, {
						ImageColor3 = Color3.fromRGB(180, 180, 180),
						ImageTransparency = 0.35,
					})
					TrackTween(tween)
					tween:Play()
				end
			end

			TabContent.Visible = true
			if Tabs[TabIndex] and Tabs[TabIndex].SlideTween then
				Tabs[TabIndex].SlideTween:Cancel()
			end
			if HadPreviousTab then
				ContainerWrapper.Position = UDim2.new(0, 12, 0, 8 + SlideDirection * SlideTravel)
			else
				ContainerWrapper.Position = UDim2.new(0, 12, 0, 8)
			end
			ContainerWrapper.Visible = true

			if HadPreviousTab then
				local InTween = TweenService:Create(ContainerWrapper, SlideInfo, {
					Position = UDim2.new(0, 12, 0, 8),
				})
				if Tabs[TabIndex] then
					Tabs[TabIndex].SlideTween = InTween
				end
				TrackTween(InTween)
				InTween:Play()
			end

			TabText.TextColor3 = Color3.fromRGB(230, 230, 230)

			if HoverTween then
				HoverTween:Cancel()
				HoverTween = nil
			end

			TabBtn.BackgroundColor3 = Solace.TabColor
			TabBtn.BackgroundTransparency = Solace.TabTransparency

			if TabIcon then
				TabIcon.ImageTransparency = 0
				TabIcon.ImageColor3 = Color3.fromRGB(230, 230, 230)
			end

			CurrentTab = TabIndex
			SelectorSpring.SetGoal(GetTabOffset(), 6)

			if TabScroll[TabIndex] then
				Container.CanvasPosition = TabScroll[TabIndex]
			else
				Container.CanvasPosition = Vector2.zero
				TabScroll[TabIndex] = Vector2.zero
			end

			ScrollConnection = TrackConnection(Container:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
				SaveScroll(TabIndex, Container)
			end))

			RefreshSliders(TabIndex)
			SearchTab(SearchBox.Text)
		end

		TrackConnection(TabBtn.MouseButton1Click:Connect(SelectTab))

		TrackConnection(TabBtn.MouseEnter:Connect(function()
			if CurrentTab ~= TabIndex then
				if HoverTween then
					HoverTween:Cancel()
				end
				local Info = TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				HoverTween = TweenService:Create(TabBtn, Info, {
					BackgroundColor3 = Solace.TabColor,
					BackgroundTransparency = 0.82,
				})
				TrackTween(HoverTween)
				HoverTween:Play()
			end
		end))

		TrackConnection(TabBtn.MouseLeave:Connect(function()
			if CurrentTab ~= TabIndex then
				if HoverTween then
					HoverTween:Cancel()
				end
				local Info = TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				HoverTween = TweenService:Create(TabBtn, Info, {
					BackgroundColor3 = Solace.ElementColor,
					BackgroundTransparency = 1,
				})
				TrackTween(HoverTween)
				HoverTween:Play()
			end
		end))

		Tabs[TabIndex] = {
			Name = config.Name,
			Button = TabBtn,
			Text = TabText,
			Icon = TabIcon,
			Content = TabContent,
			Elements = {},
			DropdownClosers = {},
			ContainerWrapper = ContainerWrapper,
			Container = Container,
			ElementOrder = 0,
			Select = SelectTab,
		}

		if config.Default then
			DefaultTab = TabIndex
		end

		local TabMethods = {}

		local function GetContainer()
			return Tabs[TabIndex].Container
		end

		local function NextOrder()
			Tabs[TabIndex].ElementOrder = Tabs[TabIndex].ElementOrder + 1
			return Tabs[TabIndex].ElementOrder
		end

		function TabMethods.Button(config)
			config = ApplyAliases(config)
			local TargetContainer = GetContainer()
			local Order = NextOrder()
			local HasDescription = config.Description and config.Description ~= ""
			local FrameHeight = 46

			local CollapseEnable = config.CollapseEnable or false
			local CollapseCount = config.CollapseCount or 1
			local CollapseDefault = config.CollapseDefault or false
			local IsCollapsed = not CollapseDefault
			local Icon = config.Icon or ""

			local BtnFrame = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = Solace.ElementTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, FrameHeight),
				ZIndex = 1,
				LayoutOrder = Order,
			})

			Solace.Instance("UICorner", {
				Parent = BtnFrame,
				CornerRadius = UDim.new(0, 16),
			})

			local Btn = Solace.Instance("TextButton", {
				Parent = BtnFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 1, 0),
				Position = UDim2.new(0, 0, 0, 0),
				FontFace = Solace.Font,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
				AutoButtonColor = false,
			})

			if HasDescription then
				Btn.Position = UDim2.new(0, 0, 0, -8)
				Solace.Instance("TextLabel", {
					Parent = BtnFrame,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -20, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.Font,
					Text = config.Description,
					TextColor3 = Color3.fromRGB(140, 140, 140),
					TextSize = 12,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextWrapped = false,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 2,
				})
			end

			Solace.Instance("UIPadding", {
				Parent = Btn,
				PaddingLeft = UDim.new(0, 10),
			})

			local IconImage = nil
			if Icon ~= "" then
				local IconAsset = GetIcon(Icon)
				if IconAsset then
					IconImage = Solace.Instance("ImageLabel", {
						Parent = BtnFrame,
						BackgroundTransparency = 1,
						Size = UDim2.new(0, 16, 0, 16),
						Position = UDim2.new(1, -26, 0.5, -8),
						Image = IconAsset,
						ImageColor3 = Color3.fromRGB(180, 180, 180),
						ZIndex = 2,
					})
				end
			end

			local CollapseArrow = nil
			local CollapseLine = nil
			local TargetElements = {}
			local CollapseCooldown = false
			local CollapseCooldownTime = 0.32

			if CollapseEnable then
				local ArrowOffset = (Icon ~= "" and IconImage) and -46 or -26

				CollapseArrow = Solace.Instance("ImageLabel", {
					Parent = BtnFrame,
					BackgroundTransparency = 1,
					Size = UDim2.new(0, 16, 0, 16),
					Position = UDim2.new(1, ArrowOffset, 0.5, -8),
					Image = "rbxassetid://10709791437",
					ImageColor3 = Color3.fromRGB(180, 180, 180),
					Rotation = CollapseDefault and 90 or 0,
					ZIndex = 1,
				})

				CollapseLine = Solace.Instance("Frame", {
					Parent = BtnFrame,
					BackgroundColor3 = Color3.fromRGB(255, 255, 255),
					Size = UDim2.new(0, 0, 0, 2),
					Position = UDim2.new(0, 5, 1, 0),
					ZIndex = 2,
					Visible = CollapseDefault,
				})

				Solace.Instance("UIGradient", {
					Parent = CollapseLine,
					Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, DarkenColor(Solace.Accent)),
						ColorSequenceKeypoint.new(0.5, Solace.Accent),
						ColorSequenceKeypoint.new(1, DarkenColor(Solace.Accent)),
					}),
				})

				Btn.Size = UDim2.new(1, -30, 1, 0)

				task.defer(function()
					local ActiveTab = Tabs[TabIndex]
					local ButtonFound = false
					local ElementsToHide = 0

					for _, ElementData in ipairs(ActiveTab.Elements) do
						if ElementData.Instance == BtnFrame then
							ButtonFound = true
						elseif ButtonFound and ElementsToHide < CollapseCount then
							table.insert(TargetElements, ElementData.Instance)
							ElementsToHide = ElementsToHide + 1
							if ElementData.Type == "Dropdown" and ElementData.Instance.Parent then
								for _, sibling in ipairs(ElementData.Instance.Parent:GetChildren()) do
									if
										sibling.Name == "List"
										and sibling.LayoutOrder == ElementData.Instance.LayoutOrder + 1
									then
										table.insert(TargetElements, sibling)
										break
									end
								end
							end
						end
					end

					for _, element in ipairs(TargetElements) do
						if element and element.Parent and element.Name ~= "List" then
							element.Visible = CollapseDefault
						end
					end

					if CollapseDefault and CollapseLine then
						CollapseLine.Size = UDim2.new(1, -10, 0, 2)
					end
				end)
			end

			TrackConnection(Btn.MouseEnter:Connect(function()
				local tween = TweenService:Create(
					BtnFrame,
					TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{
						BackgroundTransparency = 0.48,
					}
				)
				TrackTween(tween)
				tween:Play()
			end))

			TrackConnection(Btn.MouseLeave:Connect(function()
				local tween = TweenService:Create(
					BtnFrame,
					TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{
						BackgroundTransparency = Solace.ElementTransparency,
					}
				)
				TrackTween(tween)
				tween:Play()
			end))

			TrackConnection(Btn.MouseButton1Down:Connect(function()
				local tween1 = TweenService:Create(
					BtnFrame,
					TweenInfo.new(0.14, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{
						BackgroundTransparency = 0.28,
					}
				)
				TrackTween(tween1)
				tween1:Play()
			end))

			TrackConnection(Btn.MouseButton1Up:Connect(function()
				local tween1 = TweenService:Create(
					BtnFrame,
					TweenInfo.new(0.14, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{
						BackgroundTransparency = 0.48,
					}
				)
				TrackTween(tween1)
				tween1:Play()
			end))

			local function ToggleCollapse()
				if not CollapseEnable or CollapseCooldown then
					return
				end

				CollapseCooldown = true
				IsCollapsed = not IsCollapsed

				local tween = TweenService:Create(
					CollapseArrow,
					TweenInfo.new(0.4, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{
						Rotation = IsCollapsed and 0 or 90,
					}
				)
				TrackTween(tween)
				tween:Play()

				if CollapseLine then
					if not IsCollapsed then
						CollapseLine.Visible = true
						CollapseLine.Size = UDim2.new(0, 0, 0, 2)
						local GradientTween = TweenService:Create(
							CollapseLine,
							TweenInfo.new(0.4, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
							{
								Size = UDim2.new(1, -10, 0, 2),
							}
						)
						TrackTween(GradientTween)
						GradientTween:Play()
					else
						local GradientTween = TweenService:Create(
							CollapseLine,
							TweenInfo.new(0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
							{
								Size = UDim2.new(0, 0, 0, 2),
							}
						)
						TrackTween(GradientTween)
						GradientTween:Play()
						GradientTween.Completed:Once(function()
							CollapseLine.Visible = false
						end)
					end
				end

				for i, element in ipairs(TargetElements) do
					if element and element.Parent then
						local HeaderButton = element:FindFirstChild("Header")
						if HeaderButton then
							local arrow = HeaderButton:FindFirstChild("Chevron")
							if arrow and arrow.Rotation > 0 then
								local NextElement = TargetElements[i + 1]
								if NextElement and NextElement.Name == "List" and NextElement.Visible then
									NextElement.Visible = false
									NextElement.Size = UDim2.new(1, 0, 0, 0)
									arrow.Rotation = 0
								end
							end
						end

						if element.Name == "List" then
							element.Visible = false
							element.Size = UDim2.new(1, 0, 0, 0)
						elseif IsCollapsed then
							local CloseTween = TweenService:Create(
								element,
								TweenInfo.new(0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.In),
								{
									Position = UDim2.new(0, 0, 0, -15),
									Size = UDim2.new(
										element.Size.X.Scale,
										element.Size.X.Offset,
										element.Size.Y.Scale * 0.9,
										element.Size.Y.Offset * 0.9
									),
								}
							)
							TrackTween(CloseTween)
							CloseTween:Play()

							CloseTween.Completed:Once(function()
								element.Visible = false
								element.Size = UDim2.new(
									element.Size.X.Scale,
									element.Size.X.Offset,
									element.Size.Y.Scale / 0.9,
									element.Size.Y.Offset / 0.9
								)
								element.Position = UDim2.new(0, 0, 0, 0)
							end)
						else
							element.Visible = true
							element.Position = UDim2.new(0, 0, 0, -15)
							element.Size = UDim2.new(
								element.Size.X.Scale,
								element.Size.X.Offset,
								element.Size.Y.Scale * 0.9,
								element.Size.Y.Offset * 0.9
							)

							local OpenTween = TweenService:Create(
								element,
								TweenInfo.new(0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
								{
									Position = UDim2.new(0, 0, 0, 0),
									Size = UDim2.new(
										element.Size.X.Scale,
										element.Size.X.Offset,
										element.Size.Y.Scale / 0.9,
										element.Size.Y.Offset / 0.9
									),
								}
							)
							TrackTween(OpenTween)
							OpenTween:Play()
						end
					end
				end

				task.delay(CollapseCooldownTime, function()
					CollapseCooldown = false
				end)
			end

			TrackConnection(Btn.MouseButton1Click:Connect(function()
				if CollapseEnable then
					ToggleCollapse()
				end
				task.spawn(function()
					Solace.Callback(config.Callback)
				end)
			end))

			TargetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Button",
				Name = config.Name,
				Instance = BtnFrame,
			}

			table.insert(Tabs[TabIndex].Elements, element)

			return CreateElement(BtnFrame, "Button", config, {})
		end

		function TabMethods.Toggle(config)
			config = ApplyAliases(config)
			local TargetContainer = GetContainer()
			local Order = NextOrder()
			local HasDescription = config.Description and config.Description ~= ""
			local FrameHeight = 46

			local Toggle = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = Solace.ElementTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, FrameHeight),
				ZIndex = 1,
				LayoutOrder = Order,
			})

			Solace.Instance("UICorner", {
				Parent = Toggle,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = Toggle,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -60, 1, 0),
				Position = HasDescription and UDim2.new(0, 10, 0, -8) or UDim2.new(0, 10, 0, 0),
				FontFace = Solace.Font,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
				Name = "Title",
			})

			if HasDescription then
				Solace.Instance("TextLabel", {
					Parent = Toggle,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -70, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.Font,
					Text = config.Description,
					TextColor3 = Color3.fromRGB(140, 140, 140),
					TextSize = 12,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextWrapped = false,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 2,
				})
			end

			local ToggleRail = Solace.Instance("Frame", {
				Parent = Toggle,
				BackgroundColor3 = Color3.fromRGB(50, 50, 50),
				Size = UDim2.new(0, 36, 0, 18),
				Position = UDim2.new(1, -46, 0.5, -9),
				ZIndex = 2,
				BorderSizePixel = 0,
				BorderColor3 = Color3.fromRGB(38, 38, 38),
				Name = "Track",
			})

			Solace.Instance("UICorner", {
				Parent = ToggleRail,
				CornerRadius = UDim.new(1, 0),
			})

			local ToggleKnob = Solace.Instance("Frame", {
				Parent = ToggleRail,
				BackgroundColor3 = Color3.fromRGB(180, 180, 180),
				Size = UDim2.new(0, 14, 0, 14),
				Position = UDim2.new(0, 2, 0.5, -7),
				ZIndex = 3,
				BorderSizePixel = 1,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				Name = "Thumb",
			})

			Solace.Instance("UICorner", {
				Parent = ToggleKnob,
				CornerRadius = UDim.new(1, 0),
			})

			local State = config.Default and true or false
			Toggle:SetAttribute("State", State)

			local IsToggling = false

			local function GetValue()
				return Toggle:GetAttribute("State") == true
			end

			local function UpdateToggle()
				local Info = TweenInfo.new(0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				local enabled = GetValue()
				local RailTween = TweenService:Create(ToggleRail, Info, {
					BackgroundColor3 = enabled and Solace.Accent or Color3.fromRGB(50, 50, 50),
				})
				local KnobTween = TweenService:Create(ToggleKnob, Info, {
					Position = enabled and UDim2.new(0, 20, 0.5, -7) or UDim2.new(0, 2, 0.5, -7),
					BackgroundColor3 = enabled and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(180, 180, 180),
				})
				TrackTween(RailTween)
				TrackTween(KnobTween)
				RailTween:Play()
				KnobTween:Play()
			end

			local function SetValue(NewState)
				NewState = NewState and true or false
				Toggle:SetAttribute("State", NewState)
				UpdateToggle()
				task.spawn(function()
					Solace.Callback(config.Callback, NewState)
				end)
			end

			UpdateToggle()
			task.spawn(function()
				Solace.Callback(config.Callback, State)
			end)

			OnTap({ ToggleRail, ToggleKnob, Toggle }, function()
				if IsToggling then
					return
				end
				IsToggling = true
				SetValue(not GetValue())
				task.delay(0.12, function()
					IsToggling = false
				end)
			end)

			TargetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Toggle",
				Name = config.Name,
				Id = GetElementId(config),
				Instance = Toggle,
			}

			table.insert(Tabs[TabIndex].Elements, element)

			table.insert(Solace.SavedElements, {
				Element = element,
				TabName = Tabs[TabIndex].Name,
				GetValue = GetValue,
				SetValue = SetValue,
			})

			return CreateElement(Toggle, "Toggle", config, {
				SetValue = SetValue,
				GetValue = GetValue,
			})
		end

		function TabMethods.Checkbox(config)
			config = ApplyAliases(config)
			local TargetContainer = GetContainer()
			local Order = NextOrder()
			local HasDescription = config.Description and config.Description ~= ""
			local FrameHeight = 46

			local Checkbox = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = Solace.ElementTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, FrameHeight),
				ZIndex = 1,
				LayoutOrder = Order,
			})

			Solace.Instance("UICorner", {
				Parent = Checkbox,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = Checkbox,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -60, 1, 0),
				Position = HasDescription and UDim2.new(0, 10, 0, -8) or UDim2.new(0, 10, 0, 0),
				FontFace = Solace.Font,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
				Name = "Title",
			})

			if HasDescription then
				Solace.Instance("TextLabel", {
					Parent = Checkbox,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -70, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.Font,
					Text = config.Description,
					TextColor3 = Color3.fromRGB(140, 140, 140),
					TextSize = 12,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextWrapped = false,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 2,
				})
			end

			local CheckboxBox = Solace.Instance("Frame", {
				Parent = Checkbox,
				BackgroundColor3 = Color3.fromRGB(50, 50, 50),
				Size = UDim2.new(0, 24, 0, 24),
				Position = UDim2.new(1, -34, 0.5, -12),
				ZIndex = 2,
				BorderSizePixel = 0,
				BorderColor3 = Color3.fromRGB(38, 38, 38),
				Name = "Box",
			})

			Solace.Instance("UICorner", {
				Parent = CheckboxBox,
				CornerRadius = UDim.new(0, 7),
			})

			local CheckIcon = Solace.Instance("ImageLabel", {
				Parent = CheckboxBox,
				BackgroundTransparency = 1,
				Size = UDim2.new(0, 16, 0, 16),
				Position = UDim2.new(0.5, -8, 0.5, -8),
				Image = Icons["check"],
				ImageColor3 = Color3.fromRGB(0, 0, 0),
				ImageTransparency = 1,
				ZIndex = 3,
				Name = "Check",
			})

			local State = config.Default and true or false
			Checkbox:SetAttribute("State", State)

			local IsChecking = false

			local function GetValue()
				return Checkbox:GetAttribute("State") == true
			end

			local function UpdateCheckbox()
				local Info = TweenInfo.new(0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				local checked = GetValue()
				local BoxTween = TweenService:Create(CheckboxBox, Info, {
					BackgroundColor3 = checked and Solace.Accent or Color3.fromRGB(50, 50, 50),
				})
				local IconGoal = { ImageTransparency = checked and 0 or 1 }
				if checked then
					IconGoal.ImageColor3 = Color3.fromRGB(255, 255, 255)
				end
				local IconTween = TweenService:Create(CheckIcon, Info, IconGoal)
				TrackTween(BoxTween)
				TrackTween(IconTween)
				BoxTween:Play()
				IconTween:Play()
			end

			local function SetValue(NewState)
				NewState = NewState and true or false
				Checkbox:SetAttribute("State", NewState)
				UpdateCheckbox()
				task.spawn(function()
					Solace.Callback(config.Callback, NewState)
				end)
			end

			UpdateCheckbox()
			task.spawn(function()
				Solace.Callback(config.Callback, State)
			end)

			OnTap({ CheckboxBox, CheckIcon, Checkbox }, function()
				if IsChecking then
					return
				end
				IsChecking = true
				SetValue(not GetValue())
				task.delay(0.12, function()
					IsChecking = false
				end)
			end)

			TargetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Checkbox",
				Name = config.Name,
				Id = GetElementId(config),
				Instance = Checkbox,
			}

			table.insert(Tabs[TabIndex].Elements, element)

			table.insert(Solace.SavedElements, {
				Element = element,
				TabName = Tabs[TabIndex].Name,
				GetValue = GetValue,
				SetValue = SetValue,
			})

			return CreateElement(Checkbox, "Checkbox", config, {
				SetValue = SetValue,
				GetValue = GetValue,
			})
		end

		function TabMethods.Dropdown(config)
			config = ApplyAliases(config)
			local TargetContainer = GetContainer()
			local Order = NextOrder()
			local HasDescription = config.Description and config.Description ~= ""
			local FrameHeight = 46

			local Dropdown = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = Solace.ElementTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, FrameHeight),
				ZIndex = 1,
				LayoutOrder = Order,
			})

			Solace.Instance("UICorner", {
				Parent = Dropdown,
				CornerRadius = UDim.new(0, 16),
			})

			local DropdownButton = Solace.Instance("TextButton", {
				Name = "Header",
				Parent = Dropdown,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 1, 0),
				FontFace = Solace.Font,
				Text = "",
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				ZIndex = 2,
				AutoButtonColor = false,
			})

			Solace.Instance("TextLabel", {
				Parent = DropdownButton,
				BackgroundTransparency = 1,
				Size = UDim2.new(0.6, 0, 1, 0),
				Position = HasDescription and UDim2.new(0, 10, 0, -8) or UDim2.new(0, 10, 0, 0),
				FontFace = Solace.Font,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
			})

			if HasDescription then
				Solace.Instance("TextLabel", {
					Parent = DropdownButton,
					BackgroundTransparency = 1,
					Size = UDim2.new(0.6, -10, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.Font,
					Text = config.Description,
					TextColor3 = Color3.fromRGB(140, 140, 140),
					TextSize = 12,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextWrapped = false,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 2,
				})
			end

			local Options = config.Options or {}
			local SelectedValue = config.Default or (Options[1] or "None")
			local IsMulti = config.Multi or false
			local SelectedValues = {}

			if IsMulti then
				if typeof(config.Default) == "table" then
					for _, value in ipairs(config.Default) do
						if table.find(Options, value) then
							table.insert(SelectedValues, value)
						end
					end
				elseif config.Default and table.find(Options, config.Default) then
					table.insert(SelectedValues, config.Default)
				end
			end

			local function DisplayText(value)
				if typeof(value) == "table" then
					if #value > 0 then
						local DisplayText = table.concat(value, ", ")
						return DisplayText:sub(1, 20) .. (#DisplayText > 20 and "..." or "")
					else
						return "None"
					end
				else
					return value and tostring(value) or "None"
				end
			end

			local Selected = Solace.Instance("TextLabel", {
				Parent = DropdownButton,
				BackgroundTransparency = 1,
				Size = UDim2.new(0.3, -21, 1, 0),
				Position = UDim2.new(0.65, 5, 0, 0),
				FontFace = Solace.Font,
				Text = IsMulti and DisplayText(SelectedValues) or DisplayText(SelectedValue),
				TextColor3 = Color3.fromRGB(255, 255, 255),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Right,
				ZIndex = 2,
			})

			local Arrow = Solace.Instance("ImageLabel", {
				Parent = DropdownButton,
				BackgroundTransparency = 1,
				Size = UDim2.new(0, 16, 0, 16),
				Position = UDim2.new(1, -26, 0.5, -8),
				Image = "rbxassetid://10709791437",
				ImageColor3 = Color3.fromRGB(180, 180, 180),
				Rotation = 0,
				ZIndex = 1,
				Name = "Chevron",
			})

			local DropFrame = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = 0.55,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, 0),
				ZIndex = 2,
				LayoutOrder = NextOrder(),
				ClipsDescendants = true,
				Visible = false,
				Name = "List",
			})

			Solace.Instance("UIPadding", {
				Parent = DropFrame,
				PaddingTop = UDim.new(0, 3),
			})

			Solace.Instance("UICorner", {
				Parent = DropFrame,
				CornerRadius = UDim.new(0, 16),
			})

			local OptionsHolder = Solace.Instance("ScrollingFrame", {
				Parent = DropFrame,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 1, 0),
				Position = UDim2.new(0, 0, 0, 0),
				CanvasSize = UDim2.new(0, 0, 0, 0),
				AutomaticCanvasSize = Enum.AutomaticSize.Y,
				ScrollBarThickness = 0,
				ScrollBarImageTransparency = 1,
				ZIndex = 2,
				BorderSizePixel = 1,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				ScrollingEnabled = true,
				CanvasPosition = Vector2.zero,
			})

			Solace.Instance("UIListLayout", {
				Parent = OptionsHolder,
				Padding = UDim.new(0, 2),
				HorizontalAlignment = Enum.HorizontalAlignment.Center,
				SortOrder = Enum.SortOrder.LayoutOrder,
			})

			Solace.Instance("UIPadding", {
				Parent = OptionsHolder,
				PaddingLeft = UDim.new(0, 5),
				PaddingRight = UDim.new(0, 5),
				PaddingTop = UDim.new(0, 5),
				PaddingBottom = UDim.new(0, 5),
			})

			local IsOpen = false
			local DropdownId = TabIndex .. "_" .. tostring(config.Name or Order)

			local function ForceClose()
				if IsOpen then
					IsOpen = false
					DropFrame.Visible = false
					DropFrame.Size = UDim2.new(1, 0, 0, 0)
					Arrow.Rotation = 0
				end
			end
			table.insert(Tabs[TabIndex].DropdownClosers, ForceClose)

			TrackConnection(OptionsHolder:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
				if IsOpen and OptionsHolder then
					DropdownScroll[DropdownId] = OptionsHolder.CanvasPosition
				end
			end))

			local function ResizeList()
				local OptionHeight = 28
				local PaddingBetween = 2
				local VerticalPadding = 10
				local MaxHeight = 150
				local NumOptions = #Options

				local CalculatedHeight = NumOptions * OptionHeight
					+ (NumOptions > 0 and (NumOptions - 1) * PaddingBetween + VerticalPadding or 0)
				local FinalHeight = math.min(CalculatedHeight, MaxHeight)

				local tween = TweenInfo.new(0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

				if IsOpen then
					DropFrame.Visible = true
					DropFrame.Size = UDim2.new(1, 0, 0, 0)

					if DropdownScroll[DropdownId] then
						OptionsHolder.CanvasPosition = DropdownScroll[DropdownId]
					else
						OptionsHolder.CanvasPosition = Vector2.zero
						DropdownScroll[DropdownId] = Vector2.zero
					end

					local tween1 = TweenService:Create(DropFrame, tween, {
						Size = UDim2.new(1, 0, 0, FinalHeight),
					})
					TrackTween(tween1)
					tween1:Play()

					if #Options > 0 then
						local tween2 = TweenService:Create(Arrow, tween, {
							Rotation = 90,
						})
						TrackTween(tween2)
						tween2:Play()
					end
				else
					local tween1 = TweenService:Create(DropFrame, tween, {
						Size = UDim2.new(1, 0, 0, 0),
					})
					TrackTween(tween1)
					tween1:Play()

					if #Options > 0 then
						local tween2 = TweenService:Create(Arrow, tween, {
							Rotation = 0,
						})
						TrackTween(tween2)
						tween2:Play()
					end

					task.delay(0.25, function()
						if not IsOpen then
							DropFrame.Visible = false
						end
					end)
				end
			end

			local function FireCallback()
				local value = IsMulti and SelectedValues or SelectedValue
				task.spawn(function()
					Solace.Callback(config.Callback, value)
				end)
			end

			local function RefreshText()
				local NewText
				if IsMulti then
					NewText = DisplayText(SelectedValues)
				else
					NewText = DisplayText(SelectedValue)
				end

				Selected.TextTransparency = 1
				Selected.Text = NewText

				local Info = TweenInfo.new(0.38, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				local tween = TweenService:Create(Selected, Info, {
					TextTransparency = 0,
				})
				TrackTween(tween)
				tween:Play()
			end

			local OptionItems = {}

			local function SelectOption(option, selected)
				local item = OptionItems[option]
				if not item then
					return
				end
				item.Bar.Set(selected)
				local ColorTween = TweenService:Create(
					item.Button,
					TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{ TextColor3 = selected and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(140, 140, 140) }
				)
				TrackTween(ColorTween)
				ColorTween:Play()
			end

			local function PopulateOptions()
				OptionItems = {}
				for _, child in ipairs(OptionsHolder:GetChildren()) do
					if child:IsA("TextButton") or child:IsA("TextLabel") then
						child:Destroy()
					end
				end

				if IsOpen then
					for i, opt in ipairs(Options) do
						local IsSelected
						if IsMulti then
							IsSelected = table.find(SelectedValues, opt) ~= nil
						else
							IsSelected = opt == SelectedValue
						end

						local OptBtn = Solace.Instance("TextButton", {
							Parent = OptionsHolder,
							BackgroundColor3 = Color3.fromRGB(38, 38, 38),
							BackgroundTransparency = 1,
							BorderColor3 = Color3.fromRGB(55, 55, 55),
							BorderSizePixel = 0,
							Size = UDim2.new(1, -4, 0, 28),
							FontFace = Solace.Font,
							Text = tostring(opt),
							TextColor3 = IsSelected and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(140, 140, 140),
							TextSize = 14,
							ZIndex = 3,
							AutoButtonColor = false,
							LayoutOrder = i,
						})

						OptBtn.BackgroundTransparency = 1
						OptBtn.TextTransparency = 1

						local FadeInfo =
							TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, 0, false, i * 0.03)
						local tween = TweenService:Create(OptBtn, FadeInfo, {
							BackgroundTransparency = 1,
							TextTransparency = 0,
						})
						TrackTween(tween)
						tween:Play()

						Solace.Instance("UICorner", {
							Parent = OptBtn,
							CornerRadius = UDim.new(0, 8),
						})

						local OptionBar = CreateSelector(OptBtn, 0, IsSelected, 4)
						OptionItems[opt] = { Button = OptBtn, Bar = OptionBar }

						local TextInfo = TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
						OptBtn.TextColor3 = IsSelected and Color3.fromRGB(140, 140, 140) or Color3.fromRGB(90, 90, 90)
						local TextTween = TweenService:Create(OptBtn, TextInfo, {
							TextColor3 = IsSelected and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(140, 140, 140),
						})
						TrackTween(TextTween)
						TextTween:Play()

						TrackConnection(OptBtn.MouseButton1Click:Connect(function()
							if IsMulti then
								local index = table.find(SelectedValues, opt)
								if index then
									table.remove(SelectedValues, index)
								else
									table.insert(SelectedValues, opt)
								end
								SelectOption(opt, index == nil)
								RefreshText()
								FireCallback()
							elseif opt ~= SelectedValue then
								SelectOption(SelectedValue, false)
								SelectedValue = opt
								SelectOption(opt, true)
								RefreshText()
								FireCallback()
							end
						end))
					end
				end

				ResizeList()
			end

			if #Options > 0 then
				PopulateOptions()
				FireCallback()
			end

			TrackConnection(DropdownButton.MouseButton1Click:Connect(function()
				IsOpen = not IsOpen
				PopulateOptions()
			end))

			local function SetOptions(NewOptions)
				Options = NewOptions or {}
				if IsMulti then
					SelectedValues = {}
				else
					SelectedValue = Options[1] or "None"
				end

				RefreshText()
				IsOpen = false
				PopulateOptions()
				FireCallback()
			end

			local function SetValue(value)
				if IsMulti then
					if typeof(value) == "table" then
						SelectedValues = {}
						for _, v in ipairs(value) do
							if table.find(Options, v) then
								table.insert(SelectedValues, v)
							end
						end
					elseif table.find(Options, value) then
						SelectedValues = {
							value,
						}
					end
					RefreshText()
				else
					if table.find(Options, value) then
						SelectedValue = value
						RefreshText()
					end
				end

				IsOpen = false
				PopulateOptions()
				FireCallback()
			end

			local function GetValue()
				if IsMulti then
					return SelectedValues
				end
				return SelectedValue ~= nil and SelectedValue or ""
			end

			TargetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Dropdown",
				Name = config.Name,
				Id = GetElementId(config),
				Instance = Dropdown,
			}

			table.insert(Tabs[TabIndex].Elements, element)

			table.insert(Solace.SavedElements, {
				Element = element,
				TabName = Tabs[TabIndex].Name,
				GetValue = GetValue,
				SetValue = SetValue,
			})

			return CreateElement(Dropdown, "Dropdown", config, {
				SetOptions = SetOptions,
				SetValue = SetValue,
				GetValue = GetValue,
				SetVisible = function(visible)
					if not visible then
						ForceClose()
					end
				end,
				Destroy = function()
					DropFrame:Destroy()
				end,
			})
		end

		function TabMethods.Slider(config)
			config = ApplyAliases(config)
			local TargetContainer = GetContainer()
			local Order = NextOrder()
			local HasDescription = config.Description and config.Description ~= ""
			local FrameHeight = HasDescription and 54 or 46

			local Slider = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = Solace.ElementTransparency,
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, FrameHeight),
				ZIndex = 1,
				LayoutOrder = Order,
			})

			Solace.Instance("UICorner", {
				Parent = Slider,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = Slider,
				BackgroundTransparency = 1,
				Size = UDim2.new(0, 120, 0, 16),
				Position = HasDescription and UDim2.new(0, 10, 0, 10) or UDim2.new(0, 10, 0, 15),
				FontFace = Solace.Font,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
			})

			if HasDescription then
				Solace.Instance("TextLabel", {
					Parent = Slider,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -70, 0, 16),
					Position = UDim2.new(0, 10, 0, 28),
					FontFace = Solace.Font,
					Text = config.Description,
					TextColor3 = Color3.fromRGB(140, 140, 140),
					TextSize = 12,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextWrapped = false,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 2,
				})
			end

			local SliderBar = Solace.Instance("Frame", {
				Parent = Slider,
				BackgroundColor3 = Color3.fromRGB(50, 50, 50),
				BackgroundTransparency = 0.7,
				Size = UDim2.new(0, 130, 0, 4),
				Position = UDim2.new(1, -205, 0, HasDescription and 16 or 21),
				ZIndex = 2,
				BorderSizePixel = 0,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				Name = "Track",
			})

			local ValueLabel = Solace.Instance("TextLabel", {
				Parent = Slider,
				BackgroundColor3 = Color3.fromRGB(38, 38, 38),
				BackgroundTransparency = 1,
				Size = UDim2.new(0, 50, 0, 16),
				Position = UDim2.new(1, -60, 0, HasDescription and 10 or 15),
				FontFace = Solace.Font,
				Text = "",
				TextColor3 = Color3.fromRGB(255, 255, 255),
				TextSize = 14,
				TextTransparency = 0,
				TextXAlignment = Enum.TextXAlignment.Center,
				ZIndex = 2,
				BorderSizePixel = 0,
				Name = "Value",
			})

			Solace.Instance("UICorner", {
				Parent = ValueLabel,
				CornerRadius = UDim.new(0, 8),
			})

			local FillBar = Solace.Instance("Frame", {
				Parent = SliderBar,
				BackgroundColor3 = Solace.Accent,
				Size = UDim2.new(0, 0, 1, 0),
				ZIndex = 2,
				BorderSizePixel = 0,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				Name = "Fill",
			})

			Solace.Instance("UICorner", {
				Parent = FillBar,
				CornerRadius = UDim.new(1, 0),
			})

			local SliderKnob = Solace.Instance("Frame", {
				Parent = SliderBar,
				BackgroundColor3 = Color3.fromRGB(255, 255, 255),
				Size = UDim2.new(0, 5, 0, 14),
				Position = UDim2.new(0, 0, 0.5, 0),
				AnchorPoint = Vector2.new(0.5, 0.5),
				ZIndex = 4,
				BorderSizePixel = 0,
				Name = "Thumb",
			})

			Solace.Instance("UICorner", {
				Parent = SliderKnob,
				CornerRadius = UDim.new(0, 3),
			})

			Solace.TrackSlider(Slider)

			local SliderButton = Solace.Instance("TextButton", {
				Name = "Hitbox",
				Parent = SliderBar,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 1, 0),
				Text = "",
				ZIndex = 3,
			})

			local Min = config.Min or 0
			local Max = config.Max or 100
			local Rounding = config.Rounding or 0
			local Suffix = config.Suffix or ""

			Slider:SetAttribute("Min", Min)
			Slider:SetAttribute("Max", Max)
			Slider:SetAttribute("Rounding", Rounding)
			Slider:SetAttribute("Suffix", Suffix)

			local Value = config.Default or Min
			Slider:SetAttribute("Value", Value)

			local IsDragging = false
			local DragInput = nil

			local ScrollContainer = Slider.Parent
			if ScrollContainer and not ScrollContainer:IsA("ScrollingFrame") then
				ScrollContainer = ScrollContainer.Parent
				if ScrollContainer and not ScrollContainer:IsA("ScrollingFrame") then
					ScrollContainer = ScrollContainer.Parent
				end
			end

			local function FormatValue(value)
				local FormattedValue
				local rounding = Slider:GetAttribute("Rounding")
				local suffix = Slider:GetAttribute("Suffix") or ""
				if rounding <= 0 then
					FormattedValue = tostring(math.floor(value + 0.5))
				else
					local mult = 10 ^ rounding
					FormattedValue = tostring(math.floor(value * mult + 0.5) / mult)
				end

				if suffix ~= "" then
					FormattedValue = FormattedValue .. suffix
				end

				return FormattedValue
			end

			local function RoundValue(value)
				local min = Slider:GetAttribute("Min")
				local max = Slider:GetAttribute("Max")
				local low, high = math.min(min, max), math.max(min, max)
				local rounding = Slider:GetAttribute("Rounding")
				value = math.clamp(value, low, high)
				if rounding <= 0 then
					value = math.floor(value + 0.5)
				else
					local mult = 10 ^ rounding
					value = math.floor(value * mult + 0.5) / mult
				end
				return math.clamp(value, low, high)
			end

			local function ApplyValue(value, FireCallback)
				local min = Slider:GetAttribute("Min")
				local max = Slider:GetAttribute("Max")
				Slider:SetAttribute("Value", value)
				local RelativePos = max ~= min and math.clamp((value - min) / (max - min), 0, 1) or 0
				FillBar.Size = UDim2.new(RelativePos, 0, 1, 0)
				SliderKnob.Position = UDim2.new(RelativePos, 0, 0.5, 0)
				ValueLabel.Text = FormatValue(value)
				ValueLabel.TextTransparency = 0
				if FireCallback then
					task.spawn(function()
						Solace.Callback(config.Callback, value)
					end)
				end
			end

			local function UpdateSlider(pos)
				local BarSize = SliderBar.AbsoluteSize.X
				if BarSize <= 0 then
					return
				end
				local RelativePos = math.clamp((pos - SliderBar.AbsolutePosition.X) / BarSize, 0, 1)
				local min = Slider:GetAttribute("Min")
				local max = Slider:GetAttribute("Max")
				local value = RoundValue(min + (max - min) * RelativePos)
				ApplyValue(value, value ~= Slider:GetAttribute("Value"))
			end

			TrackConnection(SliderButton.InputBegan:Connect(function(input)
				if
					input.UserInputType == Enum.UserInputType.Touch
					or input.UserInputType == Enum.UserInputType.MouseButton1
				then
					if IsDragging or (Solace.DraggingSlider and Solace.DraggingSlider ~= Slider) then
						return
					end

					IsDragging = true
					DragInput = input
					Solace.DraggingSlider = Slider

					if ScrollContainer and ScrollContainer:IsA("ScrollingFrame") then
						ScrollContainer.ScrollingEnabled = false
					end

					for _, SliderElement in ipairs(Solace.Sliders) do
						if SliderElement ~= Slider then
							local OtherHitbox = SliderElement:FindFirstChild("Track")
								and SliderElement.Track:FindFirstChild("Hitbox")
							if OtherHitbox then
								OtherHitbox.Active = false
							end
						end
					end

					UpdateSlider(input.Position.X)

					SliderKnob.Size = UDim2.new(0, 7, 0, 18)
				end
			end))

			TrackConnection(SliderButton.MouseEnter:Connect(function()
				if not Solace.DraggingSlider then
					SliderKnob.Size = UDim2.new(0, 7, 0, 18)
				end
			end))

			TrackConnection(SliderButton.MouseLeave:Connect(function()
				if not Solace.DraggingSlider then
					SliderKnob.Size = UDim2.new(0, 5, 0, 14)
				end
			end))

			TrackConnection(UserInputService.InputChanged:Connect(function(input)
				if not IsDragging or not DragInput then
					return
				end
				local UsingTouch = DragInput.UserInputType == Enum.UserInputType.Touch
				if
					(UsingTouch and input == DragInput)
					or (not UsingTouch and input.UserInputType == Enum.UserInputType.MouseMovement)
				then
					UpdateSlider(input.Position.X)
				end
			end))

			TrackConnection(UserInputService.InputEnded:Connect(function(input)
				if
					input.UserInputType == Enum.UserInputType.Touch
					or input.UserInputType == Enum.UserInputType.MouseButton1
				then
					if
						IsDragging
						and (input == DragInput or input.UserInputType == Enum.UserInputType.MouseButton1)
						and (
							input.UserInputType ~= Enum.UserInputType.MouseButton1
							or DragInput.UserInputType == Enum.UserInputType.MouseButton1
						)
					then
						IsDragging = false
						DragInput = nil
						Solace.DraggingSlider = nil

						if ScrollContainer and ScrollContainer:IsA("ScrollingFrame") then
							ScrollContainer.ScrollingEnabled = true
						end

						for _, SliderElement in ipairs(Solace.Sliders) do
							local OtherHitbox = SliderElement:FindFirstChild("Track")
								and SliderElement.Track:FindFirstChild("Hitbox")
							if OtherHitbox then
								OtherHitbox.Active = true
							end
						end

						SliderKnob.Size = UDim2.new(0, 5, 0, 14)
					end
				end
			end))

			local function SetValue(NewValue)
				ApplyValue(RoundValue(tonumber(NewValue) or Slider:GetAttribute("Min")), true)
			end

			local function GetValue()
				return Slider:GetAttribute("Value") or 0
			end

			SetValue(Value)
			TargetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Slider",
				Name = config.Name,
				Id = GetElementId(config),
				Instance = Slider,
			}

			table.insert(Tabs[TabIndex].Elements, element)

			table.insert(Solace.SavedElements, {
				Element = element,
				TabName = Tabs[TabIndex].Name,
				GetValue = GetValue,
				SetValue = SetValue,
			})

			return CreateElement(Slider, "Slider", config, {
				SetValue = SetValue,
				GetValue = GetValue,
				SetMin = function(min)
					Slider:SetAttribute("Min", min)
					SetValue(Slider:GetAttribute("Value"))
				end,
				SetMax = function(max)
					Slider:SetAttribute("Max", max)
					SetValue(Slider:GetAttribute("Value"))
				end,
				SetRounding = function(rounding)
					Slider:SetAttribute("Rounding", rounding)
					SetValue(Slider:GetAttribute("Value"))
				end,
				SetSuffix = function(suffix)
					Slider:SetAttribute("Suffix", tostring(suffix or ""))
					ValueLabel.Text = FormatValue(GetValue())
					ValueLabel.TextTransparency = 0
				end,
			})
		end

		function TabMethods.Input(config)
			config = ApplyAliases(config)
			local TargetContainer = GetContainer()
			local Order = NextOrder()
			local HasDescription = config.Description and config.Description ~= ""
			local FrameHeight = 46

			local Input = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = Solace.ElementTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, FrameHeight),
				ZIndex = 1,
				LayoutOrder = Order,
			})

			Solace.Instance("UICorner", {
				Parent = Input,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = Input,
				BackgroundTransparency = 1,
				Size = UDim2.new(0.5, 0, 1, 0),
				Position = HasDescription and UDim2.new(0, 10, 0, -8) or UDim2.new(0, 10, 0, 0),
				FontFace = Solace.Font,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
			})

			if HasDescription then
				Solace.Instance("TextLabel", {
					Parent = Input,
					BackgroundTransparency = 1,
					Size = UDim2.new(0.5, -10, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.Font,
					Text = config.Description,
					TextColor3 = Color3.fromRGB(140, 140, 140),
					TextSize = 12,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextWrapped = false,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 2,
				})
			end

			local IsNumeric = config.Numeric or false
			local Finished = config.Finished or false
			local HasIcon = config.Icon and config.Icon ~= ""
			local IconOffset = 0

			local TextBoxHolder = Solace.Instance("Frame", {
				Parent = Input,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = 0.55,
				BorderSizePixel = 0,
				Size = UDim2.new(0, 150, 0, 34),
				Position = UDim2.new(1, -162, 0.5, -17),
				ZIndex = 3,
			})

			Solace.Instance("UICorner", {
				Parent = TextBoxHolder,
				CornerRadius = UDim.new(0, 8),
			})

			local InputAccent = Solace.Instance("Frame", {
				Parent = TextBoxHolder,
				BackgroundColor3 = Color3.fromRGB(255, 255, 255),
				BackgroundTransparency = 0.3,
				BorderSizePixel = 0,
				Size = UDim2.new(1, -8, 0, 2),
				Position = UDim2.new(0, 4, 1, -4),
				ZIndex = 4,
			})

			Solace.Instance("UIGradient", {
				Parent = InputAccent,
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, DarkenColor(Solace.Accent)),
					ColorSequenceKeypoint.new(0.5, Solace.Accent),
					ColorSequenceKeypoint.new(1, DarkenColor(Solace.Accent)),
				}),
			})

			if HasIcon then
				local ResolvedIcon = GetIcon(config.Icon)
				if ResolvedIcon then
					Solace.Instance("ImageLabel", {
						Parent = TextBoxHolder,
						BackgroundTransparency = 1,
						Size = UDim2.new(0, 16, 0, 16),
						Position = UDim2.new(0, 6, 0.5, -8),
						Image = ResolvedIcon,
						ImageColor3 = config.IconColor or Color3.fromRGB(180, 180, 180),
						ZIndex = 5,
					})
					IconOffset = 22
				end
			end

			local TextBox = Solace.Instance("TextBox", {
				Parent = TextBoxHolder,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -14 - IconOffset, 1, -6),
				Position = UDim2.new(0, 8 + IconOffset, 0, 3),
				FontFace = Solace.Font,
				Text = tostring(config.Default or ""),
				PlaceholderText = config.Placeholder or (IsNumeric and "Number here" or "Text here"),
				PlaceholderColor3 = Color3.fromRGB(160, 160, 160),
				TextColor3 = Color3.fromRGB(255, 255, 255),
				TextSize = 12,
				TextScaled = false,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = HasIcon and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center,
				ClearTextOnFocus = false,
				ClipsDescendants = true,
				ZIndex = 4,
			})

			local MaxLength = 100

			local function FilterNumber(text)
				if not IsNumeric then
					return text
				end

				local filtered = string.gsub(text, "[^%d%.%-]", "")

				local _, DecimalCount = string.gsub(filtered, "%.", "")
				if DecimalCount > 1 then
					local FirstDecimal = string.find(filtered, "%.")
					filtered = string.sub(filtered, 1, FirstDecimal)
						.. string.gsub(string.sub(filtered, FirstDecimal + 1), "%.", "")
				end

				if string.find(filtered, "%-") then
					local HasNegative = string.sub(filtered, 1, 1) == "-"
					filtered = string.gsub(filtered, "%-", "")
					if HasNegative then
						filtered = "-" .. filtered
					end
				end

				return filtered
			end

			local function ClampText()
				local CurrentText = TextBox.Text

				if IsNumeric then
					CurrentText = FilterNumber(CurrentText)
				end

				if #CurrentText > MaxLength then
					CurrentText = string.sub(CurrentText, 1, MaxLength)
				end

				if CurrentText ~= TextBox.Text then
					TextBox.Text = CurrentText
				end
			end

			local function GetInputValue()
				if IsNumeric and TextBox.Text ~= "" then
					return tonumber(TextBox.Text) or 0
				end
				return TextBox.Text
			end

			local function UpdateInput()
				local value = GetInputValue()
				task.spawn(function()
					Solace.Callback(config.Callback, value)
				end)
			end

			TrackConnection(TextBox:GetPropertyChangedSignal("Text"):Connect(function()
				local before = TextBox.Text
				ClampText()
				if not Finished and TextBox.Text == before then
					UpdateInput()
				end
			end))

			TrackConnection(TextBox.FocusLost:Connect(function(EnterPressed)
				if Finished and EnterPressed then
					UpdateInput()
				end
			end))

			TrackConnection(TextBox.InputBegan:Connect(function(input)
				if
					input.UserInputType == Enum.UserInputType.Touch
					or input.UserInputType == Enum.UserInputType.MouseButton1
				then
					TextBox:CaptureFocus()
				end
			end))

			if not Finished then
				UpdateInput()
			end

			local function SetValue(NewValue)
				local text = tostring(NewValue)
				if IsNumeric then
					text = FilterNumber(text)
				end

				if #text > MaxLength then
					text = string.sub(text, 1, MaxLength)
				end

				if TextBox.Text == text or Finished then
					TextBox.Text = text
					UpdateInput()
				else
					TextBox.Text = text
				end
			end

			TargetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Input",
				Name = config.Name,
				Id = GetElementId(config),
				Instance = Input,
			}

			table.insert(Tabs[TabIndex].Elements, element)

			table.insert(Solace.SavedElements, {
				Element = element,
				TabName = Tabs[TabIndex].Name,
				GetValue = GetInputValue,
				SetValue = SetValue,
				IsAutoLoadInput = config.IsAutoLoadInput,
			})

			return CreateElement(Input, "Input", config, {
				SetValue = SetValue,
				GetValue = GetInputValue,
			})
		end

		function TabMethods.Keybind(config)
			config = ApplyAliases(config)
			local TargetContainer = GetContainer()
			local Order = NextOrder()
			local HasDescription = config.Description and config.Description ~= ""
			local FrameHeight = 46

			local KeybindFrame = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = Solace.ElementTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, FrameHeight),
				ZIndex = 1,
				LayoutOrder = Order,
			})

			Solace.Instance("UICorner", {
				Parent = KeybindFrame,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = KeybindFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -120, 0, 16),
				Position = HasDescription and UDim2.new(0, 10, 0, 8) or UDim2.new(0, 10, 0, 15),
				FontFace = Solace.Font,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
			})

			if HasDescription then
				Solace.Instance("TextLabel", {
					Parent = KeybindFrame,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -120, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.Font,
					Text = config.Description,
					TextColor3 = Color3.fromRGB(140, 140, 140),
					TextSize = 12,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextWrapped = false,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 2,
				})
			end

			local KeyLabels = {
				LeftControl = "LCtrl",
				RightControl = "RCtrl",
				LeftShift = "LShift",
				RightShift = "RShift",
				LeftAlt = "LAlt",
				RightAlt = "RAlt",
				LeftSuper = "LSuper",
				RightSuper = "RSuper",
				Return = "Enter",
				KeypadEnter = "KP Enter",
				Backspace = "Backspace",
				Escape = "Esc",
				Delete = "Del",
				Insert = "Ins",
				PageUp = "PgUp",
				PageDown = "PgDn",
				CapsLock = "Caps",
				Print = "PrtSc",
				Space = "Space",
				MouseButton1 = "MB1",
				MouseButton2 = "MB2",
				MouseButton3 = "MB3",
			}

			local function FormatKey(KeyName)
				if not KeyName or KeyName == "" or KeyName == "None" then
					return "None"
				end
				return KeyLabels[KeyName] or KeyName
			end

			local function ResolveDefault(default)
				if typeof(default) == "EnumItem" then
					return default.Name
				end
				if typeof(default) == "string" and default ~= "" then
					local map = {
						MB1 = "MouseButton1",
						MB2 = "MouseButton2",
						MB3 = "MouseButton3",
						["1"] = "One",
						["2"] = "Two",
						["3"] = "Three",
						["4"] = "Four",
						["5"] = "Five",
						["6"] = "Six",
						["7"] = "Seven",
						["8"] = "Eight",
						["9"] = "Nine",
						["0"] = "Zero",
					}
					if map[default] then
						return map[default]
					end
					for _, candidate in ipairs({ default, string.upper(default) }) do
						local ok, KeyCode = pcall(function()
							return Enum.KeyCode[candidate]
						end)
						if ok and KeyCode then
							return KeyCode.Name
						end
					end
					return default
				end
				return "None"
			end

			local CurrentKey = ResolveDefault(config.Default or "None")
			local HoldMode = config.Hold or false
			local IsListening = false
			local IsHolding = false
			local ListeningConnection = nil

			local KeyPill = Solace.Instance("Frame", {
				Parent = KeybindFrame,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = 0.55,
				BorderSizePixel = 0,
				Size = UDim2.new(0, 100, 0, 28),
				Position = UDim2.new(1, -110, 0.5, -14),
				ZIndex = 3,
			})

			Solace.Instance("UICorner", {
				Parent = KeyPill,
				CornerRadius = UDim.new(0, 8),
			})

			local KeyAccent = Solace.Instance("Frame", {
				Parent = KeyPill,
				BackgroundColor3 = Color3.fromRGB(255, 255, 255),
				BackgroundTransparency = 0.3,
				BorderSizePixel = 0,
				Size = UDim2.new(1, -8, 0, 2),
				Position = UDim2.new(0, 4, 1, -4),
				ZIndex = 4,
			})

			Solace.Instance("UIGradient", {
				Parent = KeyAccent,
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, DarkenColor(Solace.Accent)),
					ColorSequenceKeypoint.new(0.5, Solace.Accent),
					ColorSequenceKeypoint.new(1, DarkenColor(Solace.Accent)),
				}),
			})

			local KeyLabel = Solace.Instance("TextLabel", {
				Parent = KeyPill,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -8, 1, -4),
				Position = UDim2.new(0, 4, 0, 0),
				FontFace = Solace.Font,
				Text = FormatKey(CurrentKey),
				TextColor3 = Color3.fromRGB(255, 255, 255),
				TextSize = 12,
				TextXAlignment = Enum.TextXAlignment.Center,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 4,
			})

			local KeyButton = Solace.Instance("TextButton", {
				Parent = KeyPill,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 1, 0),
				Text = "",
				ZIndex = 5,
				AutoButtonColor = false,
			})

			local function StopListening()
				IsListening = false
				if ListeningConnection then
					ListeningConnection:Disconnect()
					ListeningConnection = nil
				end
				KeyLabel.Text = FormatKey(CurrentKey)
				KeyLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
			end

			local function StartListening()
				if IsListening then
					StopListening()
					return
				end
				IsListening = true
				KeyLabel.Text = "..."
				KeyLabel.TextColor3 = Color3.fromRGB(255, 255, 255)

				ListeningConnection = UserInputService.InputBegan:Connect(function(input)
					if not IsListening then
						return
					end

					if input.KeyCode == Enum.KeyCode.Escape then
						StopListening()
						return
					end

					local KeyName = nil
					if input.UserInputType == Enum.UserInputType.Keyboard then
						if input.KeyCode ~= Enum.KeyCode.Unknown then
							KeyName = input.KeyCode.Name
						end
					elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
						KeyName = "MouseButton1"
					elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
						KeyName = "MouseButton2"
					elseif input.UserInputType == Enum.UserInputType.MouseButton3 then
						KeyName = "MouseButton3"
					end

					if KeyName then
						CurrentKey = KeyName
						StopListening()
						if not HoldMode then
							task.spawn(function()
								Solace.Callback(config.Callback, CurrentKey)
							end)
						end
						if config.ChangedCallback then
							task.spawn(function()
								Solace.Callback(config.ChangedCallback, CurrentKey)
							end)
						end
					end
				end)
				TrackConnection(ListeningConnection)
			end

			TrackConnection(KeyButton.MouseButton1Click:Connect(function()
				StartListening()
			end))

			TrackConnection(KeyButton.MouseEnter:Connect(function()
				if not IsListening then
					local tween = TweenService:Create(
						KeyPill,
						TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
						{ BackgroundTransparency = 0.4 }
					)
					TrackTween(tween)
					tween:Play()
				end
			end))

			TrackConnection(KeyButton.MouseLeave:Connect(function()
				if not IsListening then
					local tween = TweenService:Create(
						KeyPill,
						TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
						{ BackgroundTransparency = 0.55 }
					)
					TrackTween(tween)
					tween:Play()
				end
			end))

			local function KeyMatches(input)
				if CurrentKey == "None" or CurrentKey == "" then
					return false
				end
				if CurrentKey == "MouseButton1" then
					return input.UserInputType == Enum.UserInputType.MouseButton1
				elseif CurrentKey == "MouseButton2" then
					return input.UserInputType == Enum.UserInputType.MouseButton2
				elseif CurrentKey == "MouseButton3" then
					return input.UserInputType == Enum.UserInputType.MouseButton3
				else
					return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode.Name == CurrentKey
				end
			end

			TrackConnection(UserInputService.InputBegan:Connect(function(input, GameProcessed)
				if IsListening or GameProcessed then
					return
				end
				if UserInputService:GetFocusedTextBox() then
					return
				end
				if not KeyMatches(input) then
					return
				end

				if HoldMode then
					IsHolding = true
					task.spawn(function()
						Solace.Callback(config.Callback, true)
					end)
				else
					task.spawn(function()
						Solace.Callback(config.Callback, CurrentKey)
					end)
				end
			end))

			TrackConnection(UserInputService.InputEnded:Connect(function(input)
				if not HoldMode or not IsHolding then
					return
				end
				if KeyMatches(input) then
					IsHolding = false
					task.spawn(function()
						Solace.Callback(config.Callback, false)
					end)
				end
			end))

			local function SetValue(NewKey)
				CurrentKey = ResolveDefault(NewKey)
				if not IsListening then
					KeyLabel.Text = FormatKey(CurrentKey)
					KeyLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
				end
			end

			local function GetValue()
				return CurrentKey
			end

			TargetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Keybind",
				Name = config.Name,
				Id = GetElementId(config),
				Instance = KeybindFrame,
			}

			table.insert(Tabs[TabIndex].Elements, element)

			table.insert(Solace.SavedElements, {
				Element = element,
				TabName = Tabs[TabIndex].Name,
				GetValue = GetValue,
				SetValue = SetValue,
			})

			return CreateElement(KeybindFrame, "Keybind", config, {
				SetValue = SetValue,
				GetValue = GetValue,
				SetKey = SetValue,
				GetKey = GetValue,
			})
		end

		function TabMethods.ColorPicker(config)
			config = ApplyAliases(config)
			local TargetContainer = GetContainer()
			local Order = NextOrder()
			local HasDescription = config.Description and config.Description ~= ""
			local FrameHeight = 46

			local CurrentColor = ParseColor(config.Default) or Color3.fromRGB(255, 255, 255)
			local HasTransparency = config.Transparency ~= nil
			local CurrentTransparency = HasTransparency and math.clamp(tonumber(config.Transparency) or 0, 0, 1) or nil

			local PickerFrame = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = Solace.ElementTransparency,
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, FrameHeight),
				ZIndex = 1,
				LayoutOrder = Order,
			})

			Solace.Instance("UICorner", {
				Parent = PickerFrame,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = PickerFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -60, 1, 0),
				Position = HasDescription and UDim2.new(0, 10, 0, -8) or UDim2.new(0, 10, 0, 0),
				FontFace = Solace.Font,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
			})

			if HasDescription then
				Solace.Instance("TextLabel", {
					Parent = PickerFrame,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -70, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.Font,
					Text = config.Description,
					TextColor3 = Color3.fromRGB(140, 140, 140),
					TextSize = 12,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextWrapped = false,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 2,
				})
			end

			local SwatchHolder = Solace.Instance("Frame", {
				Parent = PickerFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(0, 26, 0, 26),
				Position = UDim2.new(1, -36, 0.5, -13),
				ZIndex = 2,
			})

			if HasTransparency then
				local checker = Solace.Instance("ImageLabel", {
					Parent = SwatchHolder,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, 0, 1, 0),
					Image = CheckerImage,
					ImageTransparency = 0.45,
					ScaleType = Enum.ScaleType.Tile,
					TileSize = UDim2.fromOffset(40, 40),
					ZIndex = 2,
				})
				Solace.Instance("UICorner", { Parent = checker, CornerRadius = UDim.new(0, 9) })
			end

			local Swatch = Solace.Instance("TextButton", {
				Parent = SwatchHolder,
				BackgroundColor3 = CurrentColor,
				BackgroundTransparency = CurrentTransparency or 0,
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 1, 0),
				Text = "",
				AutoButtonColor = false,
				ZIndex = 3,
			})
			Solace.Instance("UICorner", { Parent = Swatch, CornerRadius = UDim.new(0, 9) })
			Solace.Instance("UIStroke", {
				Parent = Swatch,
				Color = Color3.fromRGB(255, 255, 255),
				Thickness = 1,
				Transparency = 0.8,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			})

			local function ApplyValue(color, transparency, FireCallback)
				CurrentColor = color
				if HasTransparency then
					CurrentTransparency = math.clamp(tonumber(transparency) or CurrentTransparency or 0, 0, 1)
				end
				Swatch.BackgroundColor3 = CurrentColor
				Swatch.BackgroundTransparency = CurrentTransparency or 0
				if FireCallback then
					local color3, alpha = CurrentColor, CurrentTransparency
					task.spawn(function()
						Solace.Callback(config.Callback, color3, alpha)
					end)
				end
			end

			local DialogOpen = false

			local function OpenDialog()
				if DialogOpen then
					return
				end
				DialogOpen = true

				local hue, sat, vib = CurrentColor:ToHSV()
				local alpha = CurrentTransparency or 0
				local DialogConnections = {}
				local DragMode = nil

				local function track(connection)
					table.insert(DialogConnections, connection)
					return TrackConnection(connection)
				end

				local padding = 14
				local top = 34
				local MapSize = Vector2.new(160, 158)
				local BarHeight = 192
				local HueX = 180
				local AlphaX = 200
				local InputsX = HasTransparency and 226 or 206
				local FieldWidth = 128
				local FieldHeight = 32
				local PreviewY = top + MapSize.Y + 10
				local ButtonsY = top + BarHeight + 12
				local ContentWidth = InputsX + FieldWidth
				local ContentHeight = ButtonsY + 34

				local Overlay = Solace.Instance("TextButton", {
					Parent = Main,
					BackgroundColor3 = Color3.fromRGB(0, 0, 0),
					BackgroundTransparency = 0.45,
					BorderSizePixel = 0,
					Size = UDim2.new(1, 0, 1, 0),
					Text = "",
					AutoButtonColor = false,
					ZIndex = 200,
				})
				Solace.Instance("UICorner", { Parent = Overlay, CornerRadius = UDim.new(0, 16) })

				local Dialog = Solace.Instance("Frame", {
					Parent = Overlay,
					BackgroundColor3 = Solace.BackgroundColor,
					BackgroundTransparency = Solace.Transparency,
					BorderSizePixel = 0,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.new(0, ContentWidth + padding * 2, 0, ContentHeight + padding * 2),
					Active = true,
					ZIndex = 201,
				})
				Solace.Instance("UICorner", { Parent = Dialog, CornerRadius = UDim.new(0, 16) })

				local Content = Solace.Instance("Frame", {
					Parent = Dialog,
					BackgroundTransparency = 1,
					Position = UDim2.new(0, padding, 0, padding),
					Size = UDim2.new(1, -padding * 2, 1, -padding * 2),
					ZIndex = 202,
				})

				Solace.Instance("TextLabel", {
					Parent = Content,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, 0, 0, 22),
					FontFace = Solace.BoldFont,
					Text = tostring(config.Name or "Color Picker"),
					TextColor3 = Color3.fromRGB(255, 255, 255),
					TextSize = 18,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 202,
				})

				local function CreateKnob(parent)
					local knob = Solace.Instance("Frame", {
						Parent = parent,
						AnchorPoint = Vector2.new(0.5, 0.5),
						Size = UDim2.new(0, 14, 0, 14),
						BorderSizePixel = 0,
						ZIndex = 205,
					})
					Solace.Instance("UICorner", { Parent = knob, CornerRadius = UDim.new(1, 0) })
					Solace.Instance("UIStroke", {
						Parent = knob,
						Color = Color3.fromRGB(255, 255, 255),
						Thickness = 2,
						Transparency = 0.1,
					})
					return knob
				end

				local ColorMap = Solace.Instance("ImageLabel", {
					Parent = Content,
					Position = UDim2.new(0, 0, 0, top),
					Size = UDim2.fromOffset(MapSize.X, MapSize.Y),
					Image = SaturationImage,
					BorderSizePixel = 0,
					ZIndex = 203,
				})
				Solace.Instance("UICorner", { Parent = ColorMap, CornerRadius = UDim.new(0, 8) })
				local MapKnob = CreateKnob(ColorMap)

				local HueKeypoints = {}
				for index = 0, 10 do
					table.insert(HueKeypoints, ColorSequenceKeypoint.new(index / 10, Color3.fromHSV(index / 10, 1, 1)))
				end
				local HueBar = Solace.Instance("Frame", {
					Parent = Content,
					BackgroundColor3 = Color3.fromRGB(255, 255, 255),
					BorderSizePixel = 0,
					Position = UDim2.new(0, HueX, 0, top),
					Size = UDim2.fromOffset(6, BarHeight),
					ZIndex = 203,
				})
				Solace.Instance("UICorner", { Parent = HueBar, CornerRadius = UDim.new(1, 0) })
				Solace.Instance(
					"UIGradient",
					{ Parent = HueBar, Color = ColorSequence.new(HueKeypoints), Rotation = 90 }
				)
				local HueKnob = CreateKnob(HueBar)

				local AlphaBar, AlphaFill, AlphaKnob
				if HasTransparency then
					AlphaBar = Solace.Instance("Frame", {
						Parent = Content,
						BackgroundTransparency = 1,
						Position = UDim2.new(0, AlphaX, 0, top),
						Size = UDim2.fromOffset(6, BarHeight),
						ZIndex = 203,
					})
					local AlphaChecker = Solace.Instance("ImageLabel", {
						Parent = AlphaBar,
						BackgroundTransparency = 1,
						Size = UDim2.new(1, 0, 1, 0),
						Image = CheckerImage,
						ImageTransparency = 0.45,
						ScaleType = Enum.ScaleType.Tile,
						TileSize = UDim2.fromOffset(40, 40),
						ZIndex = 203,
					})
					Solace.Instance("UICorner", { Parent = AlphaChecker, CornerRadius = UDim.new(1, 0) })
					AlphaFill = Solace.Instance("Frame", {
						Parent = AlphaBar,
						BorderSizePixel = 0,
						Size = UDim2.new(1, 0, 1, 0),
						ZIndex = 204,
					})
					Solace.Instance("UICorner", { Parent = AlphaFill, CornerRadius = UDim.new(1, 0) })
					Solace.Instance("UIGradient", {
						Parent = AlphaFill,
						Transparency = NumberSequence.new({
							NumberSequenceKeypoint.new(0, 0),
							NumberSequenceKeypoint.new(1, 1),
						}),
						Rotation = 270,
					})
					AlphaKnob = CreateKnob(AlphaBar)
				end

				local function CreatePreview(x)
					local checker = Solace.Instance("ImageLabel", {
						Parent = Content,
						BackgroundTransparency = 1,
						Position = UDim2.new(0, x, 0, PreviewY),
						Size = UDim2.fromOffset(75, 24),
						Image = CheckerImage,
						ImageTransparency = 0.45,
						ScaleType = Enum.ScaleType.Tile,
						TileSize = UDim2.fromOffset(40, 40),
						ZIndex = 203,
					})
					Solace.Instance("UICorner", { Parent = checker, CornerRadius = UDim.new(0, 8) })
					local preview = Solace.Instance("Frame", {
						Parent = checker,
						BorderSizePixel = 0,
						Size = UDim2.new(1, 0, 1, 0),
						ZIndex = 204,
					})
					Solace.Instance("UICorner", { Parent = preview, CornerRadius = UDim.new(0, 8) })
					return preview
				end

				local SolidPreview = CreatePreview(0)
				local AlphaPreview = CreatePreview(85)

				local Fields = Solace.Instance("Frame", {
					Parent = Content,
					BackgroundTransparency = 1,
					Position = UDim2.new(0, InputsX, 0, top),
					Size = UDim2.fromOffset(FieldWidth, BarHeight),
					ZIndex = 202,
				})
				Solace.Instance("UIListLayout", {
					Parent = Fields,
					Padding = UDim.new(0, 4),
					SortOrder = Enum.SortOrder.LayoutOrder,
				})

				local function CreateField(label, order)
					local field = Solace.Instance("Frame", {
						Parent = Fields,
						BackgroundColor3 = Solace.ElementColor,
						BackgroundTransparency = 0.55,
						BorderSizePixel = 0,
						Size = UDim2.fromOffset(FieldWidth, FieldHeight),
						LayoutOrder = order,
						ZIndex = 203,
					})
					Solace.Instance("UICorner", { Parent = field, CornerRadius = UDim.new(0, 8) })
					local accent = Solace.Instance("Frame", {
						Parent = field,
						BackgroundColor3 = Color3.fromRGB(255, 255, 255),
						BackgroundTransparency = 0.3,
						BorderSizePixel = 0,
						Size = UDim2.new(1, -8, 0, 2),
						Position = UDim2.new(0, 4, 1, -4),
						ZIndex = 204,
					})
					Solace.Instance("UIGradient", {
						Parent = accent,
						Color = ColorSequence.new({
							ColorSequenceKeypoint.new(0, DarkenColor(Solace.Accent)),
							ColorSequenceKeypoint.new(0.5, Solace.Accent),
							ColorSequenceKeypoint.new(1, DarkenColor(Solace.Accent)),
						}),
					})
					Solace.Instance("TextLabel", {
						Parent = field,
						BackgroundTransparency = 1,
						AnchorPoint = Vector2.new(1, 0),
						Position = UDim2.new(1, -8, 0, 0),
						Size = UDim2.new(0, 40, 1, -2),
						FontFace = Solace.Font,
						Text = label,
						TextColor3 = Color3.fromRGB(160, 160, 160),
						TextTransparency = 0.4,
						TextSize = 12,
						TextXAlignment = Enum.TextXAlignment.Right,
						ZIndex = 204,
					})
					return Solace.Instance("TextBox", {
						Parent = field,
						BackgroundTransparency = 1,
						Position = UDim2.new(0, 8, 0, 0),
						Size = UDim2.new(1, -56, 1, -2),
						FontFace = Solace.Font,
						Text = "",
						TextColor3 = Color3.fromRGB(255, 255, 255),
						TextSize = 12,
						TextXAlignment = Enum.TextXAlignment.Left,
						ClearTextOnFocus = false,
						ClipsDescendants = true,
						ZIndex = 204,
					})
				end

				local HexField = CreateField("Hex", 1)
				local RedField = CreateField("Red", 2)
				local GreenField = CreateField("Green", 3)
				local BlueField = CreateField("Blue", 4)
				local AlphaField = HasTransparency and CreateField("Alpha", 5) or nil

				local function UpdateDialog()
					local color = Color3.fromHSV(hue, sat, vib)
					ColorMap.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
					MapKnob.Position = UDim2.new(sat, 0, 1 - vib, 0)
					MapKnob.BackgroundColor3 = color
					HueKnob.Position = UDim2.new(0.5, 0, hue, 0)
					HueKnob.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
					SolidPreview.BackgroundColor3 = color
					AlphaPreview.BackgroundColor3 = color
					AlphaPreview.BackgroundTransparency = HasTransparency and alpha or 0
					HexField.Text = "#" .. color:ToHex()
					RedField.Text = tostring(math.floor(color.R * 255 + 0.5))
					GreenField.Text = tostring(math.floor(color.G * 255 + 0.5))
					BlueField.Text = tostring(math.floor(color.B * 255 + 0.5))
					if HasTransparency then
						AlphaFill.BackgroundColor3 = color
						AlphaKnob.Position = UDim2.new(0.5, 0, 1 - alpha, 0)
						AlphaKnob.BackgroundColor3 = color
						AlphaField.Text = tostring(math.floor((1 - alpha) * 100 + 0.5)) .. "%"
					end
				end

				local function CloseDialog()
					for _, connection in ipairs(DialogConnections) do
						if connection.Connected then
							connection:Disconnect()
						end
					end
					Overlay:Destroy()
					DialogOpen = false
				end

				local function PointerPosition(input)
					local inset = GuiService:GetGuiInset()
					return Vector2.new(input.Position.X + inset.X, input.Position.Y + inset.Y)
				end

				local function RelativePosition(GuiObject, input)
					local position = PointerPosition(input)
					local relative = (position - GuiObject.AbsolutePosition) / GuiObject.AbsoluteSize
					return math.clamp(relative.X, 0, 1), math.clamp(relative.Y, 0, 1)
				end

				local function UpdateFromPointer(input)
					if DragMode == "SatVib" then
						local x, y = RelativePosition(ColorMap, input)
						sat, vib = x, 1 - y
					elseif DragMode == "Hue" then
						local _, y = RelativePosition(HueBar, input)
						hue = y
					elseif DragMode == "Alpha" then
						local _, y = RelativePosition(AlphaBar, input)
						alpha = 1 - y
					end
					UpdateDialog()
				end

				local function BindDrag(GuiObject, mode)
					track(GuiObject.InputBegan:Connect(function(input)
						if
							input.UserInputType == Enum.UserInputType.MouseButton1
							or input.UserInputType == Enum.UserInputType.Touch
						then
							DragMode = mode
							UpdateFromPointer(input)
						end
					end))
				end

				BindDrag(ColorMap, "SatVib")
				BindDrag(HueBar, "Hue")
				if AlphaBar then
					BindDrag(AlphaBar, "Alpha")
				end

				track(UserInputService.InputChanged:Connect(function(input)
					if
						DragMode
						and (
							input.UserInputType == Enum.UserInputType.MouseMovement
							or input.UserInputType == Enum.UserInputType.Touch
						)
					then
						UpdateFromPointer(input)
					end
				end))

				track(UserInputService.InputEnded:Connect(function(input)
					if
						input.UserInputType == Enum.UserInputType.MouseButton1
						or input.UserInputType == Enum.UserInputType.Touch
					then
						DragMode = nil
					end
				end))

				track(HexField.FocusLost:Connect(function(EnterPressed)
					if EnterPressed then
						local color = ParseColor(HexField.Text)
						if color then
							hue, sat, vib = color:ToHSV()
						end
					end
					UpdateDialog()
				end))

				for _, channel in ipairs({ { RedField, "R" }, { GreenField, "G" }, { BlueField, "B" } }) do
					track(channel[1].FocusLost:Connect(function(EnterPressed)
						if EnterPressed then
							local color = Color3.fromHSV(hue, sat, vib)
							local rgb = {
								R = math.floor(color.R * 255 + 0.5),
								G = math.floor(color.G * 255 + 0.5),
								B = math.floor(color.B * 255 + 0.5),
							}
							rgb[channel[2]] = math.clamp(tonumber(channel[1].Text) or 0, 0, 255)
							hue, sat, vib = Color3.fromRGB(rgb.R, rgb.G, rgb.B):ToHSV()
						end
						UpdateDialog()
					end))
				end

				if AlphaField then
					track(AlphaField.FocusLost:Connect(function(EnterPressed)
						if EnterPressed then
							local opacity = math.clamp(tonumber((AlphaField.Text:gsub("%%", ""))) or 0, 0, 100)
							alpha = 1 - opacity / 100
						end
						UpdateDialog()
					end))
				end

				local Buttons = Solace.Instance("Frame", {
					Parent = Content,
					BackgroundTransparency = 1,
					Position = UDim2.new(0, 0, 0, ButtonsY),
					Size = UDim2.new(1, 0, 0, 34),
					ZIndex = 202,
				})

				local function CreateButton(text, position, primary, callback)
					local button = Solace.Instance("TextButton", {
						Parent = Buttons,
						BackgroundColor3 = primary and Solace.Accent or Solace.ElementColor,
						BackgroundTransparency = primary and 0.14 or 0.55,
						BorderSizePixel = 0,
						Position = position,
						Size = UDim2.new(0.5, -3, 1, 0),
						FontFace = Solace.Font,
						Text = text,
						TextColor3 = Color3.fromRGB(240, 240, 240),
						TextSize = 14,
						AutoButtonColor = false,
						ZIndex = 203,
					})
					Solace.Instance("UICorner", { Parent = button, CornerRadius = UDim.new(0, 7) })
					track(button.MouseButton1Click:Connect(callback))
				end

				CreateButton("Cancel", UDim2.new(0, 0, 0, 0), false, CloseDialog)
				CreateButton("Apply", UDim2.new(0.5, 3, 0, 0), true, function()
					ApplyValue(Color3.fromHSV(hue, sat, vib), alpha, true)
					CloseDialog()
				end)

				UpdateDialog()
				AnimateOpen(Dialog)
			end

			TrackConnection(Swatch.MouseButton1Click:Connect(OpenDialog))

			local function SetValue(value, transparency)
				local color = ParseColor(value)
				if type(value) == "table" and value.Transparency ~= nil then
					transparency = value.Transparency
				end
				if color then
					ApplyValue(color, transparency, true)
				end
			end

			local function GetValue()
				return CurrentColor, CurrentTransparency
			end

			task.spawn(function()
				Solace.Callback(config.Callback, CurrentColor, CurrentTransparency)
			end)

			TargetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "ColorPicker",
				Name = config.Name,
				Id = GetElementId(config),
				Instance = PickerFrame,
			}

			table.insert(Tabs[TabIndex].Elements, element)

			table.insert(Solace.SavedElements, {
				Element = element,
				TabName = Tabs[TabIndex].Name,
				GetValue = function()
					return { Color = "#" .. CurrentColor:ToHex(), Transparency = CurrentTransparency }
				end,
				SetValue = SetValue,
			})

			return CreateElement(PickerFrame, "ColorPicker", config, {
				SetValue = SetValue,
				GetValue = GetValue,
			})
		end

		TabMethods.Colorpicker = TabMethods.ColorPicker

		function TabMethods.Label(config)
			config = ApplyAliases(config)
			local TargetContainer = GetContainer()
			local Order = NextOrder()

			local LabelFrame = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = Solace.ElementTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, 40),
				ZIndex = 1,
				LayoutOrder = Order,
			})

			Solace.Instance("UICorner", {
				Parent = LabelFrame,
				CornerRadius = UDim.new(0, 16),
			})

			local IconOffset = 0
			if config.Icon then
				local ResolvedIcon = GetIcon(config.Icon)
				if ResolvedIcon then
					Solace.Instance("ImageLabel", {
						Parent = LabelFrame,
						BackgroundTransparency = 1,
						Size = UDim2.new(0, 18, 0, 18),
						Position = UDim2.new(0, 10, 0.5, -9),
						Image = ResolvedIcon,
						ImageColor3 = Color3.fromRGB(180, 180, 180),
						ZIndex = 2,
					})
					IconOffset = 33
				end
			end

			local LabelText = Solace.Instance("TextLabel", {
				Parent = LabelFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -20 - IconOffset, 1, 0),
				Position = UDim2.new(0, 10 + IconOffset, 0, 0),
				FontFace = Solace.Font,
				Text = config.Name or "Label",
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 2,
			})

			local function SetText(NewText)
				LabelText.Text = tostring(NewText)
			end

			TargetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Label",
				Name = config.Name or "Label",
				Instance = LabelFrame,
			}

			table.insert(Tabs[TabIndex].Elements, element)

			local function GetText()
				return LabelText.Text
			end

			return CreateElement(LabelFrame, "Label", config, {
				SetValue = SetText,
				GetValue = GetText,
				SetText = SetText,
				GetText = GetText,
			})
		end

		function TabMethods.Section(config)
			config = ApplyAliases(config)
			local TargetContainer = GetContainer()
			local Order = NextOrder()

			local Section = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Color3.fromRGB(255, 255, 255),
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 26),
				ZIndex = 2,
				LayoutOrder = Order,
				BorderSizePixel = 0,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				Name = "Section",
			})

			local IconOffset = 0
			local SectionIcon = nil
			if config.Icon then
				local ResolvedIcon = GetIcon(config.Icon)
				if ResolvedIcon then
					local UseGradient = config.IconGradient and config.IconGradient.Enabled
					SectionIcon = Solace.Instance("ImageLabel", {
						Parent = Section,
						BackgroundTransparency = 1,
						Size = UDim2.new(0, 20, 0, 20),
						Position = config.Center and UDim2.new(0.5, -40, 0.5, -10) or UDim2.new(0, 0, 0.5, -10),
						Image = ResolvedIcon,
						ImageColor3 = UseGradient and Color3.fromRGB(255, 255, 255)
							or (config.IconColor or Color3.fromRGB(255, 255, 255)),
						ZIndex = 2,
					})

					if UseGradient then
						Solace.Instance("UIGradient", {
							Parent = SectionIcon,
							Color = config.IconGradient.Color or ColorSequence.new({
								ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
								ColorSequenceKeypoint.new(1, Color3.fromRGB(0, 0, 255)),
							}),
							Rotation = config.IconGradient.Rotation or 0,
						})
					end
					IconOffset = config.Center and 0 or 25
				end
			end

			local SectionLabel = Solace.Instance("TextLabel", {
				Parent = Section,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -20 - IconOffset, 1, 0),
				Position = config.Center and UDim2.new(0, 10, 0, 0) or UDim2.new(0, IconOffset, 0, 0),
				FontFace = Solace.BoldFont,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(255, 255, 255),
				TextSize = 17,
				TextXAlignment = config.Center and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Center,
				ZIndex = 2,
			})

			if config.Center and SectionIcon then
				SectionIcon.Position = UDim2.new(0.5, -15 - (SectionLabel.TextBounds.X / 2), 0.5, -10)
			end

			TargetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Section",
				Name = config.Name,
				Instance = Section,
			}

			table.insert(Tabs[TabIndex].Elements, element)

			return CreateElement(Section, "Section", config, {})
		end

		function TabMethods.Paragraph(config)
			config = ApplyAliases(config)
			local TargetContainer = GetContainer()
			local Order = NextOrder()
			local FormatText = config.FormatText or false

			local function ApplyLineBreaks(text)
				return string.gsub(text, " / ", "\n")
			end

			local function ApplyFormatting(text)
				if not FormatText then
					return text
				end
				text = string.gsub(text, "%*%*(.-)%*%*", '<font color="rgb(255, 255, 255)"><b>%1</b></font>')
				text = string.gsub(text, "%*(.-)%*", "<i>%1</i>")
				text = string.gsub(text, "__(.-)__", "<u>%1</u>")
				text = string.gsub(text, "~~(.-)~~", "<s>%1</s>")
				return text
			end

			local ParagraphFrame = Solace.Instance("Frame", {
				Parent = TargetContainer,
				BackgroundColor3 = Solace.ElementColor,
				BackgroundTransparency = Solace.ElementTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				ZIndex = 1,
				LayoutOrder = Order,
			})

			Solace.Instance("UICorner", {
				Parent = ParagraphFrame,
				CornerRadius = UDim.new(0, 16),
			})

			local TitleLabel = Solace.Instance("TextLabel", {
				Parent = ParagraphFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -20, 0, 26),
				Position = UDim2.new(0, 10, 0, 5),
				FontFace = Solace.BoldFont,
				Text = config.Name or config.Title or "Paragraph",
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 16,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
			})

			local Content = Solace.Instance("TextLabel", {
				Parent = ParagraphFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -20, 0, 0),
				Position = UDim2.new(0, 10, 0, 30),
				FontFace = Solace.Font,
				Text = ApplyFormatting(ApplyLineBreaks(config.Description or config.Content or "Content")),
				TextColor3 = Color3.fromRGB(140, 140, 140),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextWrapped = true,
				TextTruncate = Enum.TextTruncate.None,
				AutomaticSize = Enum.AutomaticSize.Y,
				RichText = FormatText,
				ZIndex = 2,
			})

			Solace.Instance("UIPadding", {
				Parent = ParagraphFrame,
				PaddingBottom = UDim.new(0, 10),
			})

			local function SetTitle(NewTitle)
				TitleLabel.Text = tostring(NewTitle)
			end

			local function SetContent(NewContent)
				Content.Text = ApplyFormatting(ApplyLineBreaks(tostring(NewContent)))
			end

			TargetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Paragraph",
				Name = config.Name or config.Title or "Paragraph",
				Instance = ParagraphFrame,
			}

			table.insert(Tabs[TabIndex].Elements, element)

			return CreateElement(ParagraphFrame, "Paragraph", config, {
				SetName = SetTitle,
				SetDescription = SetContent,
				SetTitle = SetTitle,
				SetContent = SetContent,
			})
		end

		if config.Name and string.lower(config.Name) == "settings" then
			TabMethods.Section({
				Name = "Configuration",
			})

			local function HasConfig(name)
				return name ~= nil and name ~= "" and table.find(Solace.Configs, name) ~= nil
			end

			local NameInput = TabMethods.Input({
				Name = "Config Name",
				Placeholder = "Enter Name",
				Default = Solace.ActiveConfig,
				Callback = function(text)
					Solace.ActiveConfig = text
				end,
			})

			Solace.RefreshConfigs()

			local StartupButton
			local ConfigDropdown = TabMethods.Dropdown({
				Name = "Saved Configs",
				Options = Solace.Configs,
				Default = Solace.Configs[1] or "",
				Callback = function(selected)
					NameInput.SetValue(selected)
					Solace.ActiveConfig = selected
				end,
			})

			local function SaveConfig()
				local success, result = Solace.SaveConfig(Solace.ActiveConfig)
				if success then
					ConfigDropdown.SetOptions(Solace.Configs)
					ConfigDropdown.SetValue(Solace.ActiveConfig)
				else
					print("Could not save config: " .. tostring(result))
				end
			end

			TabMethods.Button({
				Name = "Save New Config",
				Callback = function()
					if HasConfig(Solace.ActiveConfig) then
						print("Config '" .. Solace.ActiveConfig .. "' already exists. Use 'Overwrite Config' instead")
						return
					end
					SaveConfig()
				end,
			})

			TabMethods.Button({
				Name = "Load Config",
				Callback = function()
					local success, result = Solace.LoadConfig(Solace.ActiveConfig)
					if not success then
						print("Could not load config: " .. tostring(result))
					end
				end,
			})

			TabMethods.Button({
				Name = "Overwrite Config",
				Callback = function()
					if not HasConfig(Solace.ActiveConfig) then
						print("Select an existing config to overwrite")
						return
					end
					SaveConfig()
				end,
			})

			TabMethods.Button({
				Name = "Delete Config",
				Callback = function()
					local DeletedConfigName = Solace.ActiveConfig
					if not HasConfig(DeletedConfigName) then
						print("Select an existing config to delete")
						return
					end

					local success, result = Solace.DeleteConfig(DeletedConfigName)
					if not success then
						print("Could not delete config: " .. tostring(result))
						return
					end

					if Solace.StartupConfig == DeletedConfigName then
						Solace.StartupConfig = ""
						Solace.StartupEnabled = false
						Solace.SaveStartup()
						StartupButton.SetName("Startup Config: None")
					end

					ConfigDropdown.SetOptions(Solace.Configs)
					local NextConfig = Solace.Configs[1] or ""
					NameInput.SetValue(NextConfig)
					Solace.ActiveConfig = NextConfig
				end,
			})

			if Solace.StartupConfig ~= "" and not HasConfig(Solace.StartupConfig) then
				Solace.StartupConfig = ""
				Solace.StartupEnabled = false
				Solace.SaveStartup()
			end

			StartupButton = TabMethods.Button({
				Name = "Startup Config: " .. (Solace.StartupConfig ~= "" and Solace.StartupConfig or "None"),
				Callback = function()
					if not HasConfig(Solace.ActiveConfig) then
						print("Select an existing config to load on startup")
						return
					end
					Solace.StartupConfig = Solace.ActiveConfig
					Solace.StartupEnabled = true
					Solace.SaveStartup()
					StartupButton.SetName("Startup Config: " .. Solace.ActiveConfig)
				end,
			})

			TabMethods.Toggle({
				Name = "Hide Identity",
				Default = Solace.HideIdentity,
				Callback = function(state)
					Solace.HideIdentity = state
					Solace.SavePrivacy()
					UpdateProfile()
				end,
			})

			TabMethods.Section({
				Name = "Interface",
			})

			TabMethods.Slider({
				Name = "UI Scale",
				Min = 75,
				Max = 125,
				Default = Solace.Scale * 100,
				Rounding = 0,
				Suffix = "%",
				Callback = function(value)
					Solace.Scale = value / 100
					local ScaleInfo = TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
					local ScaleTween = TweenService:Create(MainUIScale, ScaleInfo, {
						Scale = Solace.Scale,
					})
					TrackTween(ScaleTween)
					ScaleTween:Play()
					Solace.SaveScale()
				end,
			})

			TabMethods.Button({
				Name = "Unload UI",
				Callback = function()
					Window.Destroy()
				end,
			})

			Solace.Ignore({
				"Config Name",
				"Saved Configs",
				"Hide Identity",
				"UI Scale",
			})
		end

		local AddMethods = {
			Button = "AddButton",
			Toggle = "AddToggle",
			Checkbox = "AddCheckbox",
			Dropdown = "AddDropdown",
			Slider = "AddSlider",
			Input = "AddInput",
			Keybind = "AddKeybind",
			ColorPicker = "AddColorPicker",
			Label = "AddLabel",
			Section = "AddSection",
			Paragraph = "AddParagraph",
		}

		for ElementName, MethodName in pairs(AddMethods) do
			local BuildElement = TabMethods[ElementName]
			TabMethods[MethodName] = function(id, options)
				if type(id) == "table" then
					options = id
					id = nil
				end
				options = table.clone(options or {})
				options.Name = options.Name or options.Title
				options.Id = options.Id or id

				local ChangeListeners = {}
				local UserCallback = options.Callback
				options.Callback = function(...)
					if UserCallback then
						UserCallback(...)
					end
					for _, listener in ipairs(ChangeListeners) do
						Solace.Callback(listener, ...)
					end
				end

				local element = BuildElement(options)
				if element then
					element.OnChanged = function(first, listener)
						if first ~= element then
							listener = first
						end
						if type(listener) == "function" then
							table.insert(ChangeListeners, listener)
						end
					end
					if options.Id then
						Solace.Options[tostring(options.Id)] = element
					end
				end
				return element
			end
		end

		for name, fn in pairs(TabMethods) do
			TabMethods[name] = AllowColonCall(TabMethods, fn)
		end

		return TabMethods
	end

	local function SelectDefaultTab()
		if CurrentTab ~= nil then
			return
		end

		local TargetTabIndex = nil

		if DefaultTab ~= nil and Tabs[DefaultTab] then
			TargetTabIndex = DefaultTab
		else
			for idx in pairs(Tabs) do
				if TargetTabIndex == nil or idx < TargetTabIndex then
					TargetTabIndex = idx
				end
			end
		end

		if TargetTabIndex and Tabs[TargetTabIndex] then
			task.spawn(function()
				task.wait()
				Tabs[TargetTabIndex].Select()
			end)
		end
	end

	task.spawn(function()
		task.wait(0.01)
		SelectDefaultTab()
	end)

	if Solace.StartupEnabled and Solace.StartupConfig ~= "" then
		task.spawn(function()
			local elapsed = 0
			repeat
				task.wait(0.1)
				elapsed = elapsed + 0.1
			until #Solace.SavedElements > 0 or elapsed >= 10
			if #Solace.SavedElements > 0 then
				task.wait(0.2)
				Solace.LoadConfig(Solace.StartupConfig)
			end
		end)
	end

	function Window.Destroy()
		Solace.Destroy()
	end

	function Window.AddTab(options)
		options = table.clone(options or {})
		options.Name = options.Name or options.Title
		return Window.Tab(options)
	end

	function Window.Notify(options)
		return Solace.Notify(options)
	end

	for name, fn in pairs(Window) do
		Window[name] = AllowColonCall(Window, fn)
	end

	return Window
end

Solace.CreateWindow = Solace.Create

for name, fn in pairs(Solace) do
	if type(fn) == "function" then
		Solace[name] = AllowColonCall(Solace, fn)
	end
end

getgenv().Solace = Solace

return Solace
