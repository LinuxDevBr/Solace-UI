local runningFlagName = "IsRunning"
local previousInstance = getgenv().SolaceInstance
if type(previousInstance) == "table" and type(previousInstance.Destroy) == "function" then
	pcall(previousInstance.Destroy)
end

getgenv()[runningFlagName] = true

local safeClone = cloneref or clonereference or function(x)
	return x
end

local CoreGui = safeClone(game:GetService("CoreGui"))
local HttpService = safeClone(game:GetService("HttpService"))
local Players = safeClone(game:GetService("Players"))
local RunService = safeClone(game:GetService("RunService"))
local TweenService = safeClone(game:GetService("TweenService"))
local UserInputService = safeClone(game:GetService("UserInputService"))
local GuiService = safeClone(game:GetService("GuiService"))

local LocalPlayer = Players.LocalPlayer

getgenv().LPH_NO_VIRTUALIZE = LPH_NO_VIRTUALIZE or function(f)
	return f
end

local ExecutorName = identifyexecutor and identifyexecutor() or "Unknown"

local readfile = readfile or getgenv().readfile
local writefile = writefile or getgenv().writefile
local isfolder = isfolder or getgenv().isfolder
local makefolder = makefolder or getgenv().makefolder
local delfile = delfile or getgenv().delfile
local listfiles = listfiles or getgenv().listfiles
local getcustomasset = getcustomasset or getsynasset or getgenv().getcustomasset

local function ensureFolder(folder)
	if not isfolder then
		return
	end
	local ok, has = pcall(isfolder, folder)
	if not ok or not has then
		pcall(makefolder, folder)
	end
end

local function tryWriteFile(path, data)
	if not writefile then
		return false
	end
	return (pcall(writefile, path, data))
end

local function tryReadFile(path)
	if not readfile then
		return nil
	end
	local ok, data = pcall(readfile, path)
	if ok and data and data ~= "" then
		return data
	end
	return nil
end

local function tryDeleteFile(path)
	if not delfile then
		return false
	end
	return (pcall(delfile, path))
end

local function tryListFiles(folder)
	if not listfiles then
		return {}
	end
	local ok, files = pcall(listfiles, folder)
	if ok and files then
		return files
	end
	return {}
end

local trackedConnections = {}
local trackedTweens = setmetatable({}, { __mode = "k" })
local isDestroyed = false
local connectionsSincePrune = 0

local function trackConnection(c)
	if c then
		table.insert(trackedConnections, c)
		connectionsSincePrune = connectionsSincePrune + 1
		if connectionsSincePrune >= 200 then
			connectionsSincePrune = 0
			local alive = {}
			for _, connection in ipairs(trackedConnections) do
				if connection.Connected then
					table.insert(alive, connection)
				end
			end
			trackedConnections = alive
		end
	end
	return c
end

local function trackTween(t)
	if t then
		trackedTweens[t] = true
	end
	return t
end

local function allowColonCall(owner, fn)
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

local function applyConfigAliases(config)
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

local function createElementObject(instance, elementType, config, methods)
	local handle = { Instance = instance, Type = elementType, Name = config and (config.Name or config.Title) }
	for key, value in pairs(methods or {}) do
		handle[key] = allowColonCall(handle, value)
	end
	if handle.SetValue and not handle.Set then
		handle.Set = handle.SetValue
	end
	if handle.GetValue and not handle.Get then
		handle.Get = handle.GetValue
	end
	local customSetName = handle.SetName
	handle.SetName = allowColonCall(handle, function(newName)
		newName = tostring(newName)
		if customSetName then
			customSetName(newName)
		else
			local oldName = handle.Name
			for _, descendant in ipairs(instance:GetDescendants()) do
				if (descendant:IsA("TextLabel") or descendant:IsA("TextButton")) and descendant.Text == oldName then
					descendant.Text = newName
					break
				end
			end
		end
		handle.Name = newName
	end)
	handle.GetName = allowColonCall(handle, function()
		return handle.Name
	end)
	local customSetVisible = handle.SetVisible
	handle.SetVisible = allowColonCall(handle, function(visible)
		visible = visible and true or false
		if customSetVisible then
			customSetVisible(visible)
		end
		instance.Visible = visible
	end)
	local customDestroy = handle.Destroy
	handle.Destroy = allowColonCall(handle, function()
		if customDestroy then
			customDestroy()
		end
		for index = #Solace.SaveableElements, 1, -1 do
			local saved = Solace.SaveableElements[index]
			if saved.Element and saved.Element.Instance == instance then
				table.remove(Solace.SaveableElements, index)
			end
		end
		instance:Destroy()
	end)
	return setmetatable(handle, { __index = instance })
end

local function onTap(objects, onPress)
	local pressing = false
	local pressStart = nil
	local moved = false
	local activeInput = nil
	for _, object in ipairs(objects) do
		trackConnection(object.InputBegan:Connect(function(input)
			if
				(
					input.UserInputType == Enum.UserInputType.Touch
					or input.UserInputType == Enum.UserInputType.MouseButton1
				) and input.UserInputState == Enum.UserInputState.Begin
			then
				pressing = true
				pressStart = input.Position
				moved = false
				activeInput = input
			end
		end))
		trackConnection(object.InputChanged:Connect(function(input)
			if
				pressing
				and pressStart
				and activeInput
				and (
					input.UserInputType == Enum.UserInputType.Touch
					or input.UserInputType == Enum.UserInputType.MouseMovement
				)
			then
				local delta = input.Position - pressStart
				if math.abs(delta.X) > 5 or math.abs(delta.Y) > 5 then
					moved = true
				end
			end
		end))
		trackConnection(object.InputEnded:Connect(function(input)
			if
				(
					input.UserInputType == Enum.UserInputType.Touch
					or input.UserInputType == Enum.UserInputType.MouseButton1
				)
				and pressing
				and activeInput == input
			then
				pressing = false
				activeInput = nil
				if not moved then
					onPress()
				end
				moved = false
			end
		end))
	end
end

local LucideIcons = {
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

Solace.Debug = {
	Enabled = false,
	Users = {},
	StartTime = nil,
}

local function isDebugUser()
	if not Solace.Debug.Enabled then
		return false
	end
	local playerUserId = tostring(LocalPlayer.UserId)
	local playerName = LocalPlayer.Name
	for _, entry in ipairs(Solace.Debug.Users) do
		local entryStr = tostring(entry)
		if entryStr == playerUserId or entryStr == playerName then
			return true
		end
	end
	return false
end

local downloadedIcons = {}

local function looksLikeImage(data)
	return type(data) == "string"
		and (string.sub(data, 1, 8) == "\137PNG\r\n\26\n" or string.sub(data, 1, 3) == "\255\216\255")
end

local function downloadIconImage(url)
	if downloadedIcons[url] then
		return downloadedIcons[url]
	end
	if not getcustomasset or not writefile then
		return nil
	end
	local folder = Solace.ConfigFolder .. "/Icons"
	ensureFolder(Solace.ConfigFolder)
	ensureFolder(folder)
	local fileName = string.sub((string.gsub(string.gsub(url, "^https?://", ""), "[^%w]", "_")), -80)
	local extension = string.find(string.lower(url), "%.jpe?g") and ".jpg" or ".png"
	local path = folder .. "/" .. fileName .. extension
	if not looksLikeImage(tryReadFile(path)) then
		local ok, data = pcall(function()
			return game:HttpGet(url)
		end)
		if not ok or not looksLikeImage(data) or not tryWriteFile(path, data) then
			return nil
		end
	end
	local ok, asset = pcall(getcustomasset, path)
	if ok and type(asset) == "string" and asset ~= "" then
		downloadedIcons[url] = asset
		return asset
	end
	return nil
end

local function getIconImage(iconInput)
	if type(iconInput) ~= "string" or iconInput == "" then
		return nil
	end
	if string.find(iconInput, "^https?://") then
		return downloadIconImage(iconInput)
	end
	if string.find(iconInput, "rbxassetid://", 1, true) then
		return iconInput
	end
	local resolvedIcon = LucideIcons[iconInput]
	if resolvedIcon then
		return resolvedIcon
	end
	return iconInput
end

Solace.CustomFont = Font.fromName("BuilderSans", Enum.FontWeight.Medium)
Solace.CustomFontBold = Font.fromName("BuilderSans", Enum.FontWeight.Bold)

Solace.SliderElements = {}
Solace.CurrentActiveSlider = nil

Solace.ActiveNotifications = {}
Solace.NotificationCounter = 0

Solace.FrameTransparency = 0.58
Solace.FrameColor = Color3.fromRGB(48, 48, 48)
Solace.TabSelectedColor = Color3.fromRGB(48, 48, 48)
Solace.TabSelectedTransparency = 0.58
Solace.MainFrameColor = Color3.fromRGB(24, 24, 24)
Solace.AccentColor = Color3.fromRGB(0, 120, 212)
Solace.UITransparency = 0.1
Solace.UIScale = 0.85

local function darkenColor(color)
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, s, v * 0.4)
end

Solace.SaveExclusions = {}

Solace.SavedConfigs = {}
Solace.CurrentConfig = ""
Solace.ConfigFolder = "Solace"
Solace.ConfigSchemaVersion = 2
Solace.AutoLoadEnabled = false
Solace.AutoLoadConfig = ""
Solace.PrivacyEnabled = false

Solace.SaveableElements = {}
Solace.Options = {}
Solace.UI = nil

local function getElementId(config)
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
Solace.BackgroundSettings = {
	Image = "",
	Transparency = 0,
}

Solace.SavedResize = {
	Width = nil,
	Height = nil,
}

Solace.DefaultResize = {
	Width = 620,
	Height = 395,
}

function Solace.SetSaveExclusions(names)
	for _, name in ipairs(names) do
		Solace.SaveExclusions[name] = true
	end
end

function Solace.SetFont(fontConfig)
	local function resolveFont(value, weight)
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

	if type(fontConfig) == "table" then
		if fontConfig.Regular then
			local resolved = resolveFont(fontConfig.Regular, Enum.FontWeight.Medium)
			if resolved then
				Solace.CustomFont = resolved
			end
		end
		if fontConfig.Bold then
			local resolved = resolveFont(fontConfig.Bold, Enum.FontWeight.Bold)
			if resolved then
				Solace.CustomFontBold = resolved
			end
		end
	elseif type(fontConfig) == "string" or typeof(fontConfig) == "Font" then
		local resolvedRegular = resolveFont(fontConfig, Enum.FontWeight.Medium)
		local resolvedBold = resolveFont(fontConfig, Enum.FontWeight.Bold)
		if resolvedRegular then
			Solace.CustomFont = resolvedRegular
		end
		if resolvedBold then
			Solace.CustomFontBold = resolvedBold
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

function Solace.RegisterSliderElement(element)
	table.insert(Solace.SliderElements, element)
end

function Solace.ValidateResizeSize(width, height)
	local minWidth = 400
	local minHeight = 300
	local maxWidth = 800
	local maxHeight = 400
	width = math.clamp(width, minWidth, maxWidth)
	height = math.clamp(height, minHeight, maxHeight)
	return width, height
end

local function writeJsonFile(fileName, data)
	ensureFolder(Solace.ConfigFolder)
	return tryWriteFile(Solace.ConfigFolder .. "/" .. fileName .. ".json", HttpService:JSONEncode(data))
end

local function readJsonFile(fileName)
	local json = tryReadFile(Solace.ConfigFolder .. "/" .. fileName .. ".json")
	if not json then
		return nil
	end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, json)
	if ok and type(data) == "table" then
		return data
	end
	return nil
end

function Solace.SaveResizeSettings()
	return writeJsonFile("resize", {
		Width = Solace.SavedResize.Width,
		Height = Solace.SavedResize.Height,
	})
end

function Solace.LoadResizeSettings()
	local data = readJsonFile("resize")
	if data then
		Solace.SavedResize.Width, Solace.SavedResize.Height = Solace.ValidateResizeSize(
			tonumber(data.Width) or Solace.DefaultResize.Width,
			tonumber(data.Height) or Solace.DefaultResize.Height
		)
	end
end

function Solace.SaveAutoLoadSettings()
	return writeJsonFile("autoload", {
		Enabled = Solace.AutoLoadEnabled,
		ConfigName = Solace.AutoLoadConfig,
	})
end

function Solace.LoadAutoLoadSettings()
	local data = readJsonFile("autoload")
	if not data then
		return
	end
	Solace.AutoLoadEnabled = data.Enabled == true
	Solace.AutoLoadConfig = data.ConfigName or ""
	if
		Solace.AutoLoadEnabled
		and Solace.AutoLoadConfig ~= ""
		and not tryReadFile(Solace.ConfigFolder .. "/" .. Solace.AutoLoadConfig .. ".json")
	then
		Solace.AutoLoadConfig = ""
		Solace.AutoLoadEnabled = false
		Solace.SaveAutoLoadSettings()
	end
end

function Solace.SavePrivacySettings()
	return writeJsonFile("privacy", { Enabled = Solace.PrivacyEnabled })
end

function Solace.LoadPrivacySettings()
	local data = readJsonFile("privacy")
	if data then
		Solace.PrivacyEnabled = data.Enabled == true
	end
end

function Solace.SaveUIScaleSettings()
	return writeJsonFile("uiscale", { Scale = Solace.UIScale })
end

function Solace.LoadUIScaleSettings()
	local data = readJsonFile("uiscale")
	if data then
		Solace.UIScale = math.clamp(tonumber(data.Scale) or 0.85, 0.75, 1.25)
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

	local configData = {
		Elements = {},
		ConfigName = name,
		SchemaVersion = Solace.ConfigSchemaVersion,
		SaveTime = os.time(),
	}

	for _, elementData in ipairs(Solace.SaveableElements) do
		local element = elementData.Element
		local value = elementData.GetValue()
		if value ~= nil and not Solace.SaveExclusions[element.Name] then
			table.insert(configData.Elements, {
				Type = element.Type,
				Name = element.Name,
				TabName = elementData.TabName,
				ElementId = element.Id,
				Value = value,
			})
		end
	end

	if not writeJsonFile(name, configData) then
		return false, "Error saving configuration"
	end
	Solace.RefreshConfigList()
	return true
end

function Solace.LoadConfig(name)
	if not name or name == "" then
		return false, "Config name cannot be empty"
	end

	local configData = readJsonFile(name)
	if not configData or type(configData.Elements) ~= "table" then
		return false, "Configuration file not found or invalid"
	end
	if (tonumber(configData.SchemaVersion) or 1) > Solace.ConfigSchemaVersion then
		return false, "Configuration schema is newer than this UI"
	end

	for _, elementInfo in ipairs(configData.Elements) do
		for _, elementData in ipairs(Solace.SaveableElements) do
			local element = elementData.Element
			local matchesElement
			if elementInfo.ElementId ~= nil and elementInfo.ElementId ~= "" and element.Id ~= nil then
				matchesElement = tostring(element.Id) == tostring(elementInfo.ElementId)
			else
				matchesElement = element.Type == elementInfo.Type
					and element.Name == elementInfo.Name
					and elementData.TabName == elementInfo.TabName
			end
			if matchesElement and not elementData.IsAutoLoadInput then
				pcall(elementData.SetValue, elementInfo.Value)
			end
		end
	end

	Solace.CurrentConfig = name
	return true
end

function Solace.DeleteConfig(name)
	if not name or name == "" then
		return false, "Config name cannot be empty"
	end
	if not tryDeleteFile(Solace.ConfigFolder .. "/" .. name .. ".json") then
		return false, "Error deleting configuration"
	end
	Solace.RefreshConfigList()
	return true
end

function Solace.RefreshConfigList()
	Solace.SavedConfigs = {}
	for _, file in ipairs(tryListFiles(Solace.ConfigFolder)) do
		local configName = string.match(file, "([^/\\]+)%.json$")
		if configName and not SettingsFiles[configName] then
			table.insert(Solace.SavedConfigs, configName)
		end
	end
	return true, Solace.SavedConfigs
end

function Solace.SafeCallback(Function, ...)
	if not Function then
		return
	end
	if isDestroyed then
		return
	end

	local success, errorMessage = pcall(Function, ...)

	if not success then
		local errorText = "Unknown error occurred"
		if errorMessage then
			if type(errorMessage) == "string" then
				local _, i = errorMessage:find(":%d+:")
				if not i then
					errorText = errorMessage
				else
					errorText = errorMessage:sub(i + 1)
				end
			elseif type(errorMessage) == "table" and errorMessage.message then
				errorText = tostring(errorMessage.message)
			else
				errorText = tostring(errorMessage)
			end
		end
		print("Callback error:", errorText)
		Solace.Notify({
			Title = "Callback Error",
			Content = errorText,
			Duration = 5,
		})
	end
end

function Solace.RepositionNotifications()
	local spacing = 10
	local startOffset = 10

	for i, notificationData in ipairs(Solace.ActiveNotifications) do
		if notificationData.Frame and notificationData.Frame.Parent then
			local yOffset = startOffset

			for j = 1, i - 1 do
				if
					Solace.ActiveNotifications[j]
					and Solace.ActiveNotifications[j].Frame
					and Solace.ActiveNotifications[j].Frame.Parent
				then
					yOffset = yOffset + Solace.ActiveNotifications[j].Frame.Size.Y.Offset + spacing
				end
			end

			local targetPosition = UDim2.new(
				1,
				-notificationData.Frame.Size.X.Offset - 15,
				1,
				-yOffset - notificationData.Frame.Size.Y.Offset
			)
			local tweenInfo = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

			local tween = TweenService:Create(notificationData.Frame, tweenInfo, {
				Position = targetPosition,
			})

			trackTween(tween)
			tween:Play()
		end
	end
end

function Solace.RemoveNotification(notificationId)
	for i, notificationData in ipairs(Solace.ActiveNotifications) do
		if notificationData.Id == notificationId then
			table.remove(Solace.ActiveNotifications, i)
			break
		end
	end
	Solace.RepositionNotifications()
end

local function getInterfaceParent()
	if RunService:IsStudio() then
		return LocalPlayer:FindFirstChild("PlayerGui") or LocalPlayer.PlayerGui
	elseif gethui then
		return gethui()
	elseif CoreGui then
		return CoreGui
	end
	return LocalPlayer:FindFirstChild("PlayerGui") or LocalPlayer.PlayerGui
end

local function getHttpRequestFunction()
	return request or http_request or (syn and syn.request) or (fluxus and fluxus.request)
end

local function sha256(value)
	local cryptLibrary = crypt or (syn and syn.crypt)
	if cryptLibrary and cryptLibrary.hash then
		local ok, result = pcall(cryptLibrary.hash, tostring(value), "sha256")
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

local function sendKeyRequest(options)
	local requestFunction = getHttpRequestFunction()
	if not requestFunction then
		return nil, "This executor does not support HTTP requests."
	end
	local ok, response = pcall(requestFunction, options)
	if not ok or type(response) ~= "table" then
		return nil, "Could not connect to the key service."
	end
	local body = response.Body or response.body or ""
	local decoded = nil
	if body ~= "" then
		local decodeOk, result = pcall(HttpService.JSONDecode, HttpService, body)
		if decodeOk then
			decoded = result
		end
	end
	return { Status = response.StatusCode or response.status_code, Body = body, Data = decoded }, nil
end

local function getDeviceId()
	if gethwid then
		local ok, hwid = pcall(gethwid)
		if ok and hwid and hwid ~= "" then
			return tostring(hwid)
		end
	end
	local ok, clientId = pcall(function()
		return game:GetService("RbxAnalyticsService"):GetClientId()
	end)
	if ok and clientId and clientId ~= "" then
		return clientId
	end
	return tostring(LocalPlayer.UserId)
end

local function copyToClipboard(link)
	if not setclipboard then
		return false, link
	end
	return (pcall(setclipboard, link)), link
end

local function createPlatoboostProvider(provider)
	local serviceId = tostring(applyConfigAliases(provider).ServiceId or "")
	local secret = tostring(provider.Secret or "")
	local identifier = sha256(tostring(provider.Identifier or LocalPlayer.UserId))
	local host = provider.Host or "https://api.platoboost.app"
	local cachedLink = nil
	local cachedAt = 0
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
	local function getLink()
		if cachedLink and cachedAt + 600 > os.time() then
			return true, cachedLink
		end
		local response, errorMessage = sendKeyRequest({
			Url = host .. "/public/start",
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json" },
			Body = HttpService:JSONEncode({ service = serviceId, identifier = identifier }),
		})
		if not response then
			return false, errorMessage
		end
		if response.Status == 200 and response.Data and response.Data.success and response.Data.data then
			cachedLink = response.Data.data.url
			cachedAt = os.time()
			return true, cachedLink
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
		local currentNonce = nonce()
		local url = host
			.. "/public/whitelist/"
			.. serviceId
			.. "?identifier="
			.. identifier
			.. "&key="
			.. HttpService:UrlEncode(key)
			.. "&nonce="
			.. currentNonce
		local response, errorMessage = sendKeyRequest({ Url = url, Method = "GET" })
		busy = false
		if not response then
			return false, errorMessage
		end
		if response.Status ~= 200 or not response.Data or not response.Data.success then
			return false, response.Data and response.Data.message or "Invalid response from the key service."
		end
		local data = response.Data.data or {}
		if data.valid and integrity(data.hash, "true-" .. currentNonce .. "-" .. secret) then
			return true, "Key validated."
		end
		if not data.valid and string.sub(key, 1, 4) == "KEY_" then
			local redeemNonce = nonce()
			local redeemResponse, redeemError = sendKeyRequest({
				Url = host .. "/public/redeem/" .. serviceId,
				Method = "POST",
				Headers = { ["Content-Type"] = "application/json" },
				Body = HttpService:JSONEncode({ identifier = identifier, key = key, nonce = redeemNonce }),
			})
			if
				redeemResponse
				and redeemResponse.Status == 200
				and redeemResponse.Data
				and redeemResponse.Data.success
				and redeemResponse.Data.data
				and redeemResponse.Data.data.valid
				and integrity(redeemResponse.Data.data.hash, "true-" .. redeemNonce .. "-" .. secret)
			then
				return true, "Key redeemed and validated."
			end
			return false,
				redeemError
					or (redeemResponse and redeemResponse.Data and redeemResponse.Data.message)
					or "Could not redeem this key."
		end
		return false, "Invalid key."
	end
	return {
		Verify = verify,
		Copy = function()
			local success, link = getLink()
			if not success then
				return false
			end
			return copyToClipboard(link)
		end,
	}
end

local function createPandaProvider(provider)
	local serviceId = HttpService:UrlEncode(tostring(applyConfigAliases(provider).ServiceId or ""))
	local hwid = HttpService:UrlEncode(tostring(provider.Identifier or getDeviceId()))
	local host = provider.Host or "https://pandadevelopment.net"
	return {
		Verify = function(key)
			local response, errorMessage = sendKeyRequest({
				Url = host
					.. "/v2_validation?key="
					.. HttpService:UrlEncode(key)
					.. "&service="
					.. serviceId
					.. "&hwid="
					.. hwid,
				Method = "GET",
			})
			if not response then
				return false, errorMessage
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
			local response = sendKeyRequest({
				Url = host .. "/getkey?service=" .. serviceId .. "&hwid=" .. hwid,
				Method = "GET",
			})
			local link = response and response.Status == 200 and string.match(response.Body, "https?://%S+")
			if not link then
				return false
			end
			return copyToClipboard(link)
		end,
	}
end

local luarmorLibrary = nil

local function createLuarmorProvider(provider)
	local scriptId = tostring(provider.ScriptId or "")
	return {
		Verify = function(key)
			if not luarmorLibrary then
				local ok, library = pcall(function()
					return loadstring(game:HttpGet("https://sdkapi-public.luarmor.net/library.lua"))()
				end)
				if not ok or type(library) ~= "table" then
					return false, "Could not load the Luarmor library."
				end
				luarmorLibrary = library
			end
			luarmorLibrary.script_id = scriptId
			local ok, result = pcall(luarmorLibrary.check_key, key)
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

local KeyProviderBuilders = {
	platoboost = createPlatoboostProvider,
	panda = createPandaProvider,
	pandadevelopment = createPandaProvider,
	luarmor = createLuarmorProvider,
}

local function buildKeyProviders(keyConfig)
	keyConfig = applyConfigAliases(keyConfig)
	local entries = keyConfig.Providers or {}
	if keyConfig.Provider then
		entries = { keyConfig.Provider }
	end
	if entries.Type then
		entries = { entries }
	end
	local providers = {}
	for index, provider in ipairs(entries) do
		if type(provider) == "table" then
			local providerType = string.lower(tostring(provider.Type or ""))
			local resolved = nil
			if KeyProviderBuilders[providerType] then
				resolved = KeyProviderBuilders[providerType](provider)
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

local SATURATION_MAP_IMAGE = "rbxassetid://4155801252"
local CHECKER_IMAGE = "rbxassetid://14204231522"

local function parseColor(value)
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
			return parseColor(value.Color)
		end
		if tonumber(value.R) and tonumber(value.G) and tonumber(value.B) then
			return Color3.fromRGB(tonumber(value.R), tonumber(value.G), tonumber(value.B))
		end
	end
	return nil
end

local function createSpring(initialValue, onStep)
	local motor = { Value = initialValue, Velocity = 0 }
	local target = initialValue
	local frequency = 4
	local dampingRatio = 1
	local connection = nil

	local function stop()
		if connection then
			connection:Disconnect()
			connection = nil
		end
	end

	local function step(deltaTime)
		local angular = frequency * 2 * math.pi
		local offset = motor.Value - target
		local velocity = motor.Velocity
		local decay = math.exp(-dampingRatio * angular * deltaTime)
		local newPosition, newVelocity
		if dampingRatio == 1 then
			newPosition = (offset * (1 + angular * deltaTime) + velocity * deltaTime) * decay + target
			newVelocity = (velocity * (1 - angular * deltaTime) - offset * (angular * angular * deltaTime)) * decay
		else
			local c = math.sqrt(1 - dampingRatio * dampingRatio)
			local i = math.cos(angular * c * deltaTime)
			local j = math.sin(angular * c * deltaTime)
			local z = j / c
			local y = j / (angular * c)
			newPosition = (offset * (i + dampingRatio * z) + velocity * y) * decay + target
			newVelocity = (velocity * (i - z * dampingRatio) - offset * (z * angular)) * decay
		end
		return newPosition, newVelocity
	end

	function motor.SetGoal(goal, goalFrequency, goalDampingRatio)
		if goal ~= goal or goal == math.huge or goal == -math.huge then
			return
		end
		target = goal
		frequency = goalFrequency or 4
		dampingRatio = math.clamp(goalDampingRatio or 1, 0.05, 1)
		if connection then
			return
		end
		connection = RunService.RenderStepped:Connect(function(deltaTime)
			if isDestroyed then
				stop()
				return
			end
			local position, velocity = step(deltaTime)
			if position ~= position or velocity ~= velocity then
				position, velocity = target, 0
			end
			local complete = math.abs(velocity) < 0.001 and math.abs(position - target) < 0.001
			motor.Value = complete and target or position
			motor.Velocity = velocity
			onStep(motor.Value)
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
		onStep(value)
	end

	return motor
end

local function createSelectionBar(parent, x, selected, zIndex)
	local bar = Solace.Instance("Frame", {
		Parent = parent,
		BackgroundColor3 = Solace.AccentColor,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, x, 0.5, 0),
		Size = UDim2.new(0, 4, 0, 6),
		ZIndex = zIndex,
	})
	Solace.Instance("UICorner", { Parent = bar, CornerRadius = UDim.new(0, 2) })
	local sizeMotor = createSpring(6, function(value)
		bar.Size = UDim2.new(0, 4, 0, value)
	end)
	local transparencyMotor = createSpring(1, function(value)
		bar.BackgroundTransparency = value
	end)
	local selectorBar = { Instance = bar }
	function selectorBar.Set(isSelected)
		sizeMotor.SetGoal(isSelected and 14 or 6, 5, 0.45)
		transparencyMotor.SetGoal(isSelected and 0 or 1, 8)
	end
	function selectorBar.Reset()
		sizeMotor.SetInstant(6)
		transparencyMotor.SetInstant(1)
	end
	if selected then
		selectorBar.Set(true)
	end
	return selectorBar
end

local function playOpenAnimation(frame)
	local finalSize = frame.Size
	local clipsDescendants = frame.ClipsDescendants
	frame:SetAttribute("Opening", true)
	frame.ClipsDescendants = true
	frame.Size = UDim2.new(finalSize.X.Scale, finalSize.X.Offset, 0, 100)

	local sizeTween = TweenService:Create(
		frame,
		TweenInfo.new(0.8, Enum.EasingStyle.Linear, Enum.EasingDirection.Out),
		{ Size = finalSize }
	)
	trackTween(sizeTween)
	sizeTween:Play()
	sizeTween.Completed:Once(function()
		frame.ClipsDescendants = clipsDescendants
		frame:SetAttribute("Opening", nil)
	end)
end

function Solace.ValidateKeySystem(keyConfig)
	if type(keyConfig) ~= "table" or keyConfig.Enabled == false then
		return true
	end
	keyConfig = applyConfigAliases(keyConfig)
	local providers = buildKeyProviders(keyConfig)
	local savedFolder = keyConfig.Folder or Solace.ConfigFolder .. "/Keys"
	ensureFolder(Solace.ConfigFolder)
	ensureFolder(savedFolder)
	local keyPath = savedFolder .. "/" .. tostring(LocalPlayer.UserId) .. ".key"
	local selectedProvider = 1
	local function activeProviders()
		if #providers > 1 and providers[selectedProvider] then
			return { providers[selectedProvider] }
		end
		return providers
	end
	local function validate(key, candidates)
		candidates = candidates or providers
		key = tostring(key or "")
		if key == "" then
			return false, "Enter a key to continue."
		end
		if type(keyConfig.KeyValidator) == "function" then
			local ok, valid, message = pcall(keyConfig.KeyValidator, key)
			if not ok then
				return false, tostring(valid)
			end
			return valid == true, message or (valid == true and "Key validated." or "Invalid key.")
		end
		if #candidates > 0 then
			local lastMessage = "Invalid key."
			for _, provider in ipairs(candidates) do
				local ok, valid, message = pcall(provider.Verify, key)
				if ok and valid then
					return true, message or "Key validated."
				end
				lastMessage = ok and (message or lastMessage) or tostring(valid)
			end
			return false, lastMessage
		end
		local configured = keyConfig.Key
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
	if keyConfig.SaveKey then
		local savedKey = tryReadFile(keyPath)
		if savedKey then
			local valid = validate(savedKey)
			if valid then
				return true
			end
			tryDeleteFile(keyPath)
		end
	end
	local parent = getInterfaceParent()
	local keyGui = Solace.Instance("ScreenGui", {
		Name = "SolaceKeySystem",
		Parent = parent,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Global,
	})
	local keyTitle = keyConfig.Title
	if keyTitle == nil then
		keyTitle = "Key System"
	end
	local hasProviderChoice = #providers > 1
	local panel = Solace.Instance("Frame", {
		Parent = keyGui,
		Size = UDim2.new(0, 410, 0, hasProviderChoice and 250 or 210),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Solace.MainFrameColor,
		BackgroundTransparency = Solace.UITransparency,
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
		FontFace = Solace.CustomFontBold,
		Text = tostring(keyTitle),
		TextColor3 = Color3.fromRGB(255, 255, 255),
		TextSize = 21,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 1,
	})
	Solace.Instance("TextLabel", {
		Parent = panel,
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundTransparency = 1,
		FontFace = Solace.CustomFont,
		Text = keyConfig.Description or "Enter your key to continue.",
		TextColor3 = Color3.fromRGB(185, 185, 185),
		TextSize = 14,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 2,
	})
	local inputFrame = Solace.Instance("Frame", {
		Parent = panel,
		BackgroundColor3 = Solace.FrameColor,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 32),
		ZIndex = 3,
		LayoutOrder = 5,
	})
	Solace.Instance("UICorner", {
		Parent = inputFrame,
		CornerRadius = UDim.new(0, 8),
	})
	local inputAccentBar = Solace.Instance("Frame", {
		Parent = inputFrame,
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -8, 0, 2),
		Position = UDim2.new(0, 4, 1, -4),
		ZIndex = 4,
	})
	Solace.Instance("UIGradient", {
		Parent = inputAccentBar,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, darkenColor(Solace.AccentColor)),
			ColorSequenceKeypoint.new(0.5, Solace.AccentColor),
			ColorSequenceKeypoint.new(1, darkenColor(Solace.AccentColor)),
		}),
	})
	Solace.Instance("ImageLabel", {
		Parent = inputFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 20, 0, 20),
		Position = UDim2.new(0, 8, 0.5, -10),
		Image = LucideIcons["key"],
		ImageColor3 = Color3.fromRGB(255, 255, 255),
		ZIndex = 5,
	})
	local input = Solace.Instance("TextBox", {
		Parent = inputFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -42, 1, -6),
		Position = UDim2.new(0, 34, 0, 3),
		FontFace = Solace.CustomFont,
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
		FontFace = Solace.CustomFont,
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
	local getButton = Solace.Instance("TextButton", {
		Parent = actions,
		Size = UDim2.new(0.48, 0, 1, 0),
		BackgroundColor3 = Solace.AccentColor,
		BackgroundTransparency = 0.14,
		BorderSizePixel = 0,
		FontFace = Solace.CustomFont,
		Text = "Get Key",
		TextColor3 = Color3.fromRGB(240, 240, 240),
		TextSize = 14,
		AutoButtonColor = false,
	})
	local submit = Solace.Instance("TextButton", {
		Parent = actions,
		Size = UDim2.new(0.48, 0, 1, 0),
		Position = UDim2.new(0.52, 0, 0, 0),
		BackgroundColor3 = Solace.AccentColor,
		BackgroundTransparency = 0.14,
		BorderSizePixel = 0,
		FontFace = Solace.CustomFont,
		Text = "Validate",
		TextColor3 = Color3.fromRGB(240, 240, 240),
		TextSize = 14,
		AutoButtonColor = false,
	})
	Solace.Instance("UICorner", { Parent = getButton, CornerRadius = UDim.new(0, 7) })
	Solace.Instance("UICorner", { Parent = submit, CornerRadius = UDim.new(0, 7) })
	local accepted = false
	local validating = false
	if hasProviderChoice then
		local function providerIcon(provider)
			if type(provider.Icon) == "string" and string.find(provider.Icon, "%w$") then
				return getIconImage(provider.Icon)
			end
			return nil
		end

		local selector = Solace.Instance("TextButton", {
			Parent = panel,
			Size = UDim2.new(1, 0, 0, 32),
			BackgroundColor3 = Solace.FrameColor,
			BackgroundTransparency = 0.55,
			BorderSizePixel = 0,
			Text = "",
			AutoButtonColor = false,
			LayoutOrder = 3,
			ZIndex = 3,
		})
		Solace.Instance("UICorner", { Parent = selector, CornerRadius = UDim.new(0, 8) })
		local selectorIcon = Solace.Instance("ImageLabel", {
			Parent = selector,
			Size = UDim2.new(0, 20, 0, 20),
			Position = UDim2.new(0, 8, 0.5, -10),
			BackgroundTransparency = 1,
			ScaleType = Enum.ScaleType.Fit,
			ZIndex = 4,
		})
		local selectorText = Solace.Instance("TextLabel", {
			Parent = selector,
			Size = UDim2.new(1, -60, 1, 0),
			BackgroundTransparency = 1,
			FontFace = Solace.CustomFont,
			TextColor3 = Color3.fromRGB(240, 240, 240),
			TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 4,
		})
		local selectorArrow = Solace.Instance("ImageLabel", {
			Parent = selector,
			Size = UDim2.new(0, 16, 0, 16),
			Position = UDim2.new(1, -24, 0.5, -8),
			BackgroundTransparency = 1,
			Image = "rbxassetid://10709791437",
			ImageColor3 = Color3.fromRGB(180, 180, 180),
			ZIndex = 4,
		})

		local rowHeight = 32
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
		local isListOpen = false
		local tweenInfo = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

		local function setListOpen(open)
			isListOpen = open
			TweenService:Create(selectorArrow, tweenInfo, { Rotation = open and 90 or 0 }):Play()
			inputFrame.Visible = not open
			status.Visible = not open
			actions.Visible = not open
			list.Visible = open
			if open then
				list.CanvasPosition = Vector2.zero
				for index, row in ipairs(rows) do
					row.Bar.Reset()
					row.Bar.Set(index == selectedProvider)
					row.Label.TextTransparency = 1
					TweenService:Create(
						row.Label,
						TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, 0, false, index * 0.03),
						{ TextTransparency = 0 }
					):Play()
				end
			end
		end

		local function refreshProviders()
			local provider = providers[selectedProvider]
			local icon = providerIcon(provider)
			selectorIcon.Image = icon or ""
			selectorIcon.Visible = icon ~= nil
			selectorText.Position = UDim2.new(0, icon and 34 or 10, 0, 0)
			selectorText.Text = tostring(provider.Name)
			for index, row in ipairs(rows) do
				local selected = index == selectedProvider
				row.Bar.Set(selected)
				TweenService:Create(row.Label, tweenInfo, {
					TextColor3 = selected and Color3.fromRGB(240, 240, 240) or Color3.fromRGB(185, 185, 185),
				}):Play()
			end
		end

		for index, provider in ipairs(providers) do
			local icon = providerIcon(provider)
			local row = Solace.Instance("TextButton", {
				Parent = list,
				Size = UDim2.new(1, 0, 0, rowHeight),
				BackgroundColor3 = Solace.FrameColor,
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
				FontFace = Solace.CustomFont,
				Text = tostring(provider.Name),
				TextColor3 = Color3.fromRGB(185, 185, 185),
				TextSize = 13,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 5,
			})
			rows[index] =
				{ Button = row, Label = label, Bar = createSelectionBar(row, 0, index == selectedProvider, 5) }
			trackConnection(row.MouseButton1Click:Connect(function()
				if validating then
					return
				end
				if selectedProvider ~= index then
					selectedProvider = index
					status.Text = ""
					refreshProviders()
				end
				task.delay(0.3, function()
					if isListOpen then
						setListOpen(false)
					end
				end)
			end))
		end

		trackConnection(selector.MouseButton1Click:Connect(function()
			if validating then
				return
			end
			setListOpen(not isListOpen)
		end))
		refreshProviders()
	end

	local isDraggingKey = false
	local dragStartKey = nil
	local startPosKey = nil
	local keyDragConnections = {}
	local function addKeyDragConnection(c)
		table.insert(keyDragConnections, c)
		return trackConnection(c)
	end
	addKeyDragConnection(panel.InputBegan:Connect(function(input)
		if
			not panel:GetAttribute("Opening")
			and (
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			isDraggingKey = true
			dragStartKey = input.Position
			startPosKey = panel.Position
		end
	end))
	addKeyDragConnection(UserInputService.InputChanged:Connect(function(input)
		if
			isDraggingKey
			and (
				input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			local delta = input.Position - dragStartKey
			panel.Position = UDim2.new(
				startPosKey.X.Scale,
				startPosKey.X.Offset + delta.X,
				startPosKey.Y.Scale,
				startPosKey.Y.Offset + delta.Y
			)
		end
	end))
	addKeyDragConnection(UserInputService.InputEnded:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			isDraggingKey = false
		end
	end))
	trackConnection(getButton.MouseButton1Click:Connect(function()
		local copied = false
		for _, provider in ipairs(activeProviders()) do
			if provider.Copy then
				local ok, result = pcall(provider.Copy)
				copied = ok and result == true
			end
			if not copied and provider.URL then
				copied = copyToClipboard(provider.URL)
			end
			if copied then
				break
			end
		end
		if not copied and keyConfig.URL then
			copied = copyToClipboard(keyConfig.URL)
		end
		if copied then
			status.TextColor3 = Color3.fromRGB(140, 220, 160)
			status.Text = "Key link copied to clipboard."
		else
			status.TextColor3 = Color3.fromRGB(255, 130, 130)
			status.Text = "No key link has been configured."
		end
	end))
	trackConnection(submit.MouseButton1Click:Connect(function()
		if validating then
			return
		end
		validating = true
		status.TextColor3 = Color3.fromRGB(185, 185, 185)
		status.Text = "Validating..."
		local valid, message = validate(input.Text, activeProviders())
		if valid then
			accepted = true
			if keyConfig.SaveKey then
				tryWriteFile(keyPath, tostring(input.Text))
			end
			status.TextColor3 = Color3.fromRGB(140, 220, 160)
			status.Text = message or "Key validated."
		else
			status.TextColor3 = Color3.fromRGB(255, 130, 130)
			status.Text = message or "Invalid key."
		end
		validating = false
	end))
	playOpenAnimation(panel)
	while keyGui.Parent and not accepted and not isDestroyed do
		task.wait(0.05)
	end
	for _, c in ipairs(keyDragConnections) do
		if c and c.Connected then
			c:Disconnect()
		end
	end
	if keyGui and keyGui.Parent then
		keyGui:Destroy()
	end
	return accepted
end

function Solace.Notify(config)
	config = type(config) == "table" and config or {}
	local parent = getInterfaceParent()
	Solace.NotificationCounter = Solace.NotificationCounter + 1
	local notificationId = Solace.NotificationCounter

	local NotificationHolder = Solace.Instance("ScreenGui", {
		Name = "NotificationHolder_" .. notificationId,
		Parent = parent,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
	})

	local titleText = config.Name or config.Title or "Notification"
	local contentText = config.Description or config.Content or "Content"

	local notificationWidth = 240
	local notificationHeight = 76

	local Notification = Solace.Instance("Frame", {
		Parent = NotificationHolder,
		BackgroundColor3 = Solace.MainFrameColor:Lerp(Color3.new(1, 1, 1), 0.04),
		BackgroundTransparency = Solace.UITransparency,
		BorderSizePixel = 0,
		Size = UDim2.new(0, notificationWidth, 0, notificationHeight),
		Position = UDim2.new(1, notificationWidth + 20, 1, -notificationHeight - 10),
		ZIndex = 100,
	})

	local targetPosition = UDim2.new(1, -notificationWidth - 15, 1, -notificationHeight - 10)
	local entryTweenInfo = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local entryTween = TweenService:Create(Notification, entryTweenInfo, {
		Position = targetPosition,
	})
	trackTween(entryTween)
	entryTween:Play()

	Solace.Instance("UICorner", {
		Parent = Notification,
		CornerRadius = UDim.new(0, 16),
	})

	Solace.Instance("TextLabel", {
		Parent = Notification,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -24, 0, 18),
		Position = UDim2.new(0, 12, 0, 11),
		FontFace = Solace.CustomFont,
		Text = titleText,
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
		FontFace = Solace.CustomFont,
		Text = contentText,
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
		BackgroundColor3 = Solace.FrameColor,
		BackgroundTransparency = Solace.FrameTransparency,
		Size = UDim2.new(1, -24, 0, 3),
		Position = UDim2.new(0, 12, 0, notificationHeight - 10),
		ZIndex = 101,
		BorderSizePixel = 0,
	})

	Solace.Instance("UICorner", {
		Parent = ProgressBar,
		CornerRadius = UDim.new(1, 0),
	})

	local ProgressFill = Solace.Instance("Frame", {
		Parent = ProgressBar,
		BackgroundColor3 = Solace.AccentColor,
		Size = UDim2.new(0, 0, 1, 0),
		ZIndex = 101,
		BorderSizePixel = 0,
	})

	Solace.Instance("UICorner", {
		Parent = ProgressFill,
		CornerRadius = UDim.new(1, 0),
	})

	table.insert(Solace.ActiveNotifications, {
		Id = notificationId,
		Frame = Notification,
		Holder = NotificationHolder,
	})

	Solace.RepositionNotifications()

	local function closeNotification()
		if not isDestroyed then
			local exitTweenInfo = TweenInfo.new(0.16, Enum.EasingStyle.Sine, Enum.EasingDirection.In)
			local exitTween = TweenService:Create(Notification, exitTweenInfo, {
				Position = UDim2.new(
					1,
					notificationWidth + 20,
					Notification.Position.Y.Scale,
					Notification.Position.Y.Offset
				),
			})
			trackTween(exitTween)
			exitTween:Play()

			Solace.RemoveNotification(notificationId)

			task.wait(0.5)
			if NotificationHolder and NotificationHolder.Parent then
				NotificationHolder:Destroy()
			end
		end
	end

	if config.Duration then
		local progressTweenInfo = TweenInfo.new(config.Duration, Enum.EasingStyle.Linear, Enum.EasingDirection.In)
		local progressTween = TweenService:Create(ProgressFill, progressTweenInfo, {
			Size = UDim2.new(1, 0, 1, 0),
		})
		trackTween(progressTween)
		progressTween:Play()

		task.delay(config.Duration, function()
			closeNotification()
		end)
	end
end

function Solace.Destroy()
	if isDestroyed then
		return
	end
	isDestroyed = true
	getgenv()[runningFlagName] = nil
	if getgenv().SolaceInstance == Solace then
		getgenv().SolaceInstance = nil
	end

	Solace.SaveResizeSettings()
	Solace.SaveUIScaleSettings()
	for _, c in ipairs(trackedConnections) do
		if c and c.Connected then
			c:Disconnect()
		end
	end
	for t in pairs(trackedTweens) do
		t:Cancel()
	end
	trackedConnections = {}
	table.clear(trackedTweens)

	for _, notificationData in ipairs(Solace.ActiveNotifications) do
		if notificationData.Holder and notificationData.Holder.Parent then
			notificationData.Holder:Destroy()
		end
	end

	Solace.ActiveNotifications = {}
	Solace.SliderElements = {}
	Solace.SaveableElements = {}
	Solace.Options = {}
	if Solace.UI and Solace.UI.Parent then
		Solace.UI:Destroy()
	end
	Solace.UI = nil
end

Solace.Create = LPH_NO_VIRTUALIZE(function(config)
	config = applyConfigAliases(config)
	isDestroyed = false
	Solace.Debug.StartTime = tick()

	if config.ConfigFolder then
		Solace.ConfigFolder = config.ConfigFolder
	end
	if config.Font then
		Solace.SetFont(config.Font)
	end

	if config.Background then
		if config.Background.Image then
			Solace.BackgroundSettings.Image = tostring(config.Background.Image)
		end
		if config.Background.Transparency ~= nil then
			Solace.BackgroundSettings.Transparency = math.clamp(config.Background.Transparency, 0, 1)
		end
	end

	if config.AccentColor ~= nil then
		if typeof(config.AccentColor) == "Color3" then
			Solace.AccentColor = config.AccentColor
		else
			print("Create: AccentColor must be a Color3, keeping previous accent color")
		end
	end

	Solace.LoadAutoLoadSettings()
	Solace.LoadPrivacySettings()
	Solace.LoadResizeSettings()
	Solace.LoadUIScaleSettings()

	local keyAuthorized = Solace.ValidateKeySystem(config.KeySystem)
	if not keyAuthorized then
		Solace.Destroy()
		return nil
	end

	local parent = getInterfaceParent()
	local ProtectGui = protectgui or (syn and syn.protect_gui) or function() end

	local SolaceUI = Solace.Instance("ScreenGui", {
		Name = "SolaceUI",
		Parent = nil,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
	})
	Solace.UI = SolaceUI

	local antiTamperSupported = getrawmetatable ~= nil
		and setreadonly ~= nil
		and newcclosure ~= nil
		and getnamecallmethod ~= nil
		and checkcaller ~= nil

	if isDebugUser() then
		print("Executor: " .. ExecutorName)
		print("Anti-tamper protection is " .. (antiTamperSupported and "ENABLED" or "DISABLED"))
	end

	if antiTamperSupported then
		local mt = getrawmetatable(game)
		local old = mt.__namecall
		setreadonly(mt, false)
		mt.__namecall = newcclosure(function(self, ...)
			local method = getnamecallmethod()
			if self == SolaceUI and (method == "Destroy" or method == "destroy") then
				if not checkcaller() then
					if isDebugUser() then
						print("Tamper detected! External script attempted to destroy the interface")
					end
					return
				end
			end
			return old(self, ...)
		end)
		setreadonly(mt, true)
	end

	local savedWidth = Solace.SavedResize.Width or Solace.DefaultResize.Width
	local savedHeight = Solace.SavedResize.Height or Solace.DefaultResize.Height

	local uiSize = UDim2.new(0, savedWidth, 0, savedHeight)

	local Main = Solace.Instance("Frame", {
		Parent = SolaceUI,
		BackgroundColor3 = Solace.MainFrameColor,
		BorderColor3 = Color3.fromRGB(55, 55, 55),
		BackgroundTransparency = Solace.UITransparency,
		BorderSizePixel = 0,
		Size = uiSize,
		Position = UDim2.new(0.5, 0, 0.5, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Active = true,
		ZIndex = 1,
	})

	Solace.Instance("UICorner", {
		Parent = Main,
		CornerRadius = UDim.new(0, 16),
	})

	local MainUIScale = Solace.Instance("UIScale", {
		Parent = Main,
		Scale = Solace.UIScale,
	})

	if Solace.BackgroundSettings.Image and Solace.BackgroundSettings.Image ~= "" then
		Solace.BackgroundImage = Solace.Instance("ImageLabel", {
			Parent = Main,
			Image = Solace.BackgroundSettings.Image,
			ImageTransparency = Solace.BackgroundSettings.Transparency,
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

	local isDraggingMain = false
	local dragStartMain = nil
	local startPosMain = nil

	task.defer(function()
		ProtectGui(SolaceUI)
		SolaceUI.Parent = parent
		playOpenAnimation(Main)

		if isDebugUser() then
			local loadTime = tick() - Solace.Debug.StartTime
			print(string.format("Interface load time: %.3f seconds", loadTime))
		end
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

	local isResizing = false
	local startSize = uiSize
	local startPos = Vector2.zero

	trackConnection(ResizeHandle.InputBegan:Connect(function(input)
		if
			not Main:GetAttribute("Opening")
			and (
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			isResizing = true
			startSize = Main.Size
			startPos = Vector2.new(input.Position.X, input.Position.Y)
			local inputEndConnection
			inputEndConnection = trackConnection(input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					isResizing = false
					Solace.SaveResizeSettings()
					if inputEndConnection and inputEndConnection.Connected then
						inputEndConnection:Disconnect()
					end
				end
			end))
		end
	end))

	trackConnection(UserInputService.InputChanged:Connect(function(input)
		if
			isResizing
			and (
				input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			if Solace.CurrentActiveSlider then
				return
			end
			local currentPos = Vector2.new(input.Position.X, input.Position.Y)
			local delta = (currentPos - startPos) / MainUIScale.Scale

			local newWidth, newHeight =
				Solace.ValidateResizeSize(startSize.X.Offset + delta.X, startSize.Y.Offset + delta.Y)

			Main.Size = UDim2.new(0, newWidth, 0, newHeight)

			Solace.SavedResize.Width = newWidth
			Solace.SavedResize.Height = newHeight
		end
	end))

	local function setupDragHandlers(frame)
		trackConnection(frame.InputBegan:Connect(function(input)
			if
				not Main:GetAttribute("Opening")
				and (
					input.UserInputType == Enum.UserInputType.MouseButton1
					or input.UserInputType == Enum.UserInputType.Touch
				)
			then
				isDraggingMain = true
				dragStartMain = input.Position
				startPosMain = Main.Position
			end
		end))
	end

	local TopBar = Solace.Instance("Frame", {
		Parent = Main,
		BackgroundColor3 = Solace.MainFrameColor,
		BackgroundTransparency = 1,
		BorderColor3 = Color3.fromRGB(55, 55, 55),
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 30),
		ZIndex = 2,
		Active = true,
	})

	Solace.Instance("UICorner", {
		Parent = TopBar,
		CornerRadius = UDim.new(0, 16),
	})

	setupDragHandlers(TopBar)

	trackConnection(UserInputService.InputChanged:Connect(function(input)
		if
			isDraggingMain
			and (
				input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			local delta = input.Position - dragStartMain
			Main.Position = UDim2.new(
				startPosMain.X.Scale,
				startPosMain.X.Offset + delta.X,
				startPosMain.Y.Scale,
				startPosMain.Y.Offset + delta.Y
			)
		end
	end))

	trackConnection(UserInputService.InputEnded:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			if isDraggingMain then
				isDraggingMain = false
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

	local titleOffset = 12

	local TitleRow = Solace.Instance("Frame", {
		Parent = TopBar,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, titleOffset, 0, 0),
		Size = UDim2.new(1, -titleOffset, 1, 0),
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
		FontFace = Solace.CustomFont,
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
			FontFace = Solace.CustomFont,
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
		BackgroundColor3 = Solace.MainFrameColor,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 30),
		Size = UDim2.new(0, config.TabWidth or 130, 1, -30),
		ZIndex = 2,
		BorderSizePixel = 0,
		BorderColor3 = Color3.fromRGB(55, 55, 55),
		Active = true,
	})
	setupDragHandlers(TabsBar)

	local ProfileFrame = Solace.Instance("Frame", {
		Parent = TabsBar,
		BackgroundColor3 = Solace.FrameColor,
		BackgroundTransparency = Solace.FrameTransparency,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 50),
		Position = UDim2.new(0, 6, 1, -58),
		ZIndex = 3,
	})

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

	local PlayerDisplayName = Solace.Instance("TextLabel", {
		Parent = ProfileFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -52, 0, 16),
		Position = UDim2.new(0, 50, 0, 10),
		FontFace = Solace.CustomFont,
		Text = Solace.PrivacyEnabled and "Anonymous" or LocalPlayer.DisplayName,
		TextColor3 = Color3.fromRGB(240, 240, 240),
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})

	local PlayerRealName = Solace.Instance("TextLabel", {
		Parent = ProfileFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -52, 0, 14),
		Position = UDim2.new(0, 50, 0, 26),
		FontFace = Solace.CustomFont,
		Text = Solace.PrivacyEnabled and "@Anonymous" or ("@" .. LocalPlayer.Name),
		TextColor3 = Color3.fromRGB(140, 140, 140),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})

	local function UpdatePrivacyDisplay()
		if Solace.PrivacyEnabled then
			PlayerDisplayName.Text = "Anonymous"
			PlayerRealName.Text = "@Anonymous"
		else
			PlayerDisplayName.Text = LocalPlayer.DisplayName
			PlayerRealName.Text = "@" .. LocalPlayer.Name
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

	local TabSelectorFrame = Solace.Instance("Frame", {
		Parent = TabsBar,
		BackgroundTransparency = 1,
		Position = TabHolder.Position,
		Size = TabHolder.Size,
		ClipsDescendants = true,
		ZIndex = 3,
	})

	local TabSelector = Solace.Instance("Frame", {
		Parent = TabSelectorFrame,
		BackgroundColor3 = Solace.AccentColor,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.new(0, 4, 0, 0),
		Position = UDim2.new(0, 4, 0, 18),
		ZIndex = 3,
	})

	Solace.Instance("UICorner", {
		Parent = TabSelector,
		CornerRadius = UDim.new(0, 2),
	})

	local SearchFrame = Solace.Instance("Frame", {
		Parent = TabsBar,
		BackgroundColor3 = Solace.FrameColor,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -16, 0, 28),
		Position = UDim2.new(0, 8, 0, 8),
		ZIndex = 3,
	})

	Solace.Instance("UICorner", {
		Parent = SearchFrame,
		CornerRadius = UDim.new(0, 8),
	})

	local SearchAccentBar = Solace.Instance("Frame", {
		Parent = SearchFrame,
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -8, 0, 2),
		Position = UDim2.new(0, 4, 1, -4),
		ZIndex = 4,
	})

	Solace.Instance("UIGradient", {
		Parent = SearchAccentBar,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, darkenColor(Solace.AccentColor)),
			ColorSequenceKeypoint.new(0.5, Solace.AccentColor),
			ColorSequenceKeypoint.new(1, darkenColor(Solace.AccentColor)),
		}),
	})

	Solace.Instance("ImageLabel", {
		Parent = SearchFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 14, 0, 14),
		Position = UDim2.new(0, 6, 0.5, -7),
		Image = LucideIcons["search"],
		ImageColor3 = Color3.fromRGB(160, 160, 160),
		ZIndex = 5,
	})

	local SearchTextBox = Solace.Instance("TextBox", {
		Parent = SearchFrame,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -30, 1, -6),
		Position = UDim2.new(0, 26, 0, 3),
		FontFace = Solace.CustomFont,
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
	local tabOrder = 0
	local DefaultTab = nil
	local TabScrollPositions = {}
	local DropdownScrollPositions = {}

	local function GetCurrentTabPos()
		local tab = CurrentTab and Tabs[CurrentTab]
		if not tab then
			return 0
		end
		return (tab.Button.AbsolutePosition.Y - TabSelectorFrame.AbsolutePosition.Y) / MainUIScale.Scale
	end

	local SelectorSizeMotor = createSpring(0, function(value)
		TabSelector.Size = UDim2.new(0, 4, 0, value)
	end)

	local LastSelectorValue = 0
	local LastSelectorTime = 0
	local SelectorPosMotor = createSpring(0, function(value)
		local tab = CurrentTab and Tabs[CurrentTab]
		local x = 4
		if tab then
			x = (tab.Button.AbsolutePosition.X - TabSelectorFrame.AbsolutePosition.X) / MainUIScale.Scale + 4
		end
		TabSelector.Position = UDim2.new(0, x, 0, value + 18)
		local now = tick()
		local deltaTime = math.max(now - LastSelectorTime, 1 / 240)
		if LastSelectorValue ~= nil then
			SelectorSizeMotor.SetGoal((math.abs(value - LastSelectorValue) / (deltaTime * 60)) + 16)
			LastSelectorValue = value
		end
		LastSelectorTime = now
	end)

	local function SnapSelector()
		LastSelectorValue = GetCurrentTabPos() + 16
		LastSelectorTime = 0
		SelectorPosMotor.SetInstant(GetCurrentTabPos())
	end

	trackConnection(TabHolder:GetPropertyChangedSignal("CanvasPosition"):Connect(SnapSelector))
	trackConnection(MainUIScale:GetPropertyChangedSignal("Scale"):Connect(SnapSelector))

	local function ApplyTabSearch(query)
		if not CurrentTab or not Tabs[CurrentTab] then
			return
		end
		local lowerQuery = string.lower(query)
		local elements = Tabs[CurrentTab].Elements

		for _, closeDropdown in ipairs(Tabs[CurrentTab].DropdownClosers or {}) do
			closeDropdown()
		end

		if lowerQuery == "" then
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
				visibility[i] = string.find(string.lower(tostring(element.Name or "")), lowerQuery, 1, true) ~= nil
			end
		end

		for i, element in ipairs(elements) do
			if element.Type == "Section" then
				local sectionMatchesQuery = string.find(string.lower(tostring(element.Name or "")), lowerQuery, 1, true)
					~= nil
				if sectionMatchesQuery then
					visibility[i] = true
					for j = i + 1, #elements do
						if elements[j].Type == "Section" then
							break
						end
						visibility[j] = true
					end
				else
					local hasVisibleChild = false
					for j = i + 1, #elements do
						if elements[j].Type == "Section" then
							break
						end
						if visibility[j] then
							hasVisibleChild = true
							break
						end
					end
					visibility[i] = hasVisibleChild
				end
			end
		end

		for i, element in ipairs(elements) do
			if element.Instance and element.Instance.Parent then
				element.Instance.Visible = visibility[i]
			end
		end
	end

	trackConnection(SearchTextBox:GetPropertyChangedSignal("Text"):Connect(function()
		ApplyTabSearch(SearchTextBox.Text)
	end))

	trackConnection(SearchTextBox.InputBegan:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			SearchTextBox:CaptureFocus()
		end
	end))

	local Content = Solace.Instance("Frame", {
		Parent = Main,
		BackgroundColor3 = Solace.MainFrameColor,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, config.TabWidth or 130, 0, 30),
		Size = UDim2.new(1, -(config.TabWidth or 130), 1, -30),
		ClipsDescendants = true,
		ZIndex = 1,
		BorderSizePixel = 1,
		BorderColor3 = Color3.fromRGB(55, 55, 55),
	})

	trackConnection(UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or UserInputService:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == Enum.KeyCode.LeftAlt then
			SolaceUI.Enabled = not SolaceUI.Enabled
		end
	end))

	local function AnimateTabSliders(tabIndex)
		if Tabs[tabIndex] and Tabs[tabIndex].Elements then
			for _, elementData in ipairs(Tabs[tabIndex].Elements) do
				if elementData.Type == "Slider" then
					local slider = elementData.Instance
					local fillBar = slider:FindFirstChild("Bar") and slider.Bar:FindFirstChild("Fill")
					local knob = slider:FindFirstChild("Bar") and slider.Bar:FindFirstChild("Knob")

					if fillBar and knob then
						local currentValue = slider:GetAttribute("Value")
						local min = slider:GetAttribute("Min")
						local max = slider:GetAttribute("Max")
						local targetPos = max ~= min and (currentValue - min) / (max - min) or 0

						fillBar.Size = UDim2.new(targetPos, 0, 1, 0)
						knob.Position = UDim2.new(targetPos, 0, 0.5, 0)
					end
				end
			end
		end
	end

	function Window.Tab(config)
		config = applyConfigAliases(config)
		tabOrder = tabOrder + 1
		local tabIndex = tabOrder

		local SectionText = config.Section
		if SectionText and SectionText ~= "" then
			local SectionFrame = Solace.Instance("Frame", {
				Parent = TabHolder,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 20),
				ZIndex = 2,
				LayoutOrder = tabIndex * 2 - 1,
			})

			Solace.Instance("TextLabel", {
				Parent = SectionFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -5, 1, 0),
				Position = UDim2.new(0, 5, 0, 0),
				FontFace = Solace.CustomFontBold,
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
			BackgroundColor3 = Solace.FrameColor,
			BackgroundTransparency = 1,
			BorderColor3 = Color3.fromRGB(55, 55, 55),
			BorderSizePixel = 0,
			Size = UDim2.new(1, 8, 0, 36),
			Position = UDim2.new(0, -4, 0, 0),
			FontFace = Solace.CustomFont,
			Text = "",
			TextColor3 = Color3.fromRGB(240, 240, 240),
			TextSize = 14,
			ZIndex = 2,
			AutoButtonColor = false,
			LayoutOrder = tabIndex * 2,
		})

		Solace.Instance("UICorner", {
			Parent = TabBtn,
			CornerRadius = UDim.new(0, 9),
		})

		Solace.Instance("UIStroke", {
			Parent = TabBtn,
			Color = Color3.fromRGB(55, 55, 55),
			Thickness = 0,
			Transparency = 0.5,
		})

		local TabIcon
		if config.Icon then
			local resolvedIcon = getIconImage(config.Icon)
			if resolvedIcon then
				TabIcon = Solace.Instance("ImageLabel", {
					Parent = TabBtn,
					BackgroundTransparency = 1,
					Size = UDim2.new(0, 16, 0, 16),
					Position = UDim2.new(0, 14, 0.5, -8),
					Image = resolvedIcon,
					ImageColor3 = Color3.fromRGB(180, 180, 180),
					ImageTransparency = 0.35,
					ZIndex = 2,
				})
			end
		end

		local textOffset = TabIcon and 39 or 20

		local TabText = Solace.Instance("TextLabel", {
			Parent = TabBtn,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -(textOffset + 20), 1, 0),
			Position = UDim2.new(0, textOffset, 0, 0),
			FontFace = Solace.CustomFont,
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
			BackgroundColor3 = Solace.MainFrameColor,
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

		local ContainerListLayout = Solace.Instance("UIListLayout", {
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

		local scrollConnection = nil

		local function SaveScrollPosition(tabIdx, container)
			if tabIdx and container then
				TabScrollPositions[tabIdx] = container.CanvasPosition
			end
		end

		local hoverTween = nil

		local function SelectTab()
			if CurrentTab == tabIndex then
				return
			end

			local tweenInfoShrink = TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			local tabSlideInfo = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
			local slideDirection = (CurrentTab and tabIndex < CurrentTab) and -1 or 1
			local hadPreviousTab = CurrentTab ~= nil and Tabs[CurrentTab] ~= nil
			local slideTravel = Content.AbsoluteSize.Y / MainUIScale.Scale
			if slideTravel <= 0 then
				slideTravel = 300
			end

			if CurrentTab and Tabs[CurrentTab] then
				local oldTab = Tabs[CurrentTab]
				SaveScrollPosition(CurrentTab, oldTab.Container)

				if scrollConnection then
					scrollConnection:Disconnect()
					scrollConnection = nil
				end

				local oldIndex = CurrentTab
				if oldTab.SlideTween then
					oldTab.SlideTween:Cancel()
				end
				local outTween = TweenService:Create(oldTab.ContainerWrapper, tabSlideInfo, {
					Position = UDim2.new(0, 12, 0, 8 - slideDirection * slideTravel),
				})
				oldTab.SlideTween = outTween
				trackTween(outTween)
				outTween:Play()
				outTween.Completed:Once(function(state)
					if state == Enum.PlaybackState.Completed and CurrentTab ~= oldIndex then
						oldTab.Content.Visible = false
						oldTab.ContainerWrapper.Visible = false
					end
				end)

				oldTab.Text.TextTransparency = 0
				oldTab.Text.TextColor3 = Color3.fromRGB(130, 130, 130)

				oldTab.Button.BackgroundColor3 = Solace.FrameColor
				oldTab.Button.BackgroundTransparency = 1
				oldTab.Button.BorderSizePixel = 0
				oldTab.Button.BorderColor3 = Color3.fromRGB(55, 55, 55)

				local oldBtnGradient = oldTab.Button:FindFirstChildOfClass("UIGradient")
				if oldBtnGradient then
					oldBtnGradient:Destroy()
				end

				local oldStroke = oldTab.Button:FindFirstChild("UIStroke")
				if oldStroke then
					oldStroke.Thickness = 0
					local strokeGradient = oldStroke:FindFirstChild("UIGradient")
					if strokeGradient then
						strokeGradient.Transparency = NumberSequence.new(1)
					end
				end

				if oldTab.Icon then
					local tween = TweenService:Create(oldTab.Icon, tweenInfoShrink, {
						ImageColor3 = Color3.fromRGB(180, 180, 180),
						ImageTransparency = 0.35,
					})
					trackTween(tween)
					tween:Play()
				end
			end

			TabContent.Visible = true
			if Tabs[tabIndex] and Tabs[tabIndex].SlideTween then
				Tabs[tabIndex].SlideTween:Cancel()
			end
			if hadPreviousTab then
				ContainerWrapper.Position = UDim2.new(0, 12, 0, 8 + slideDirection * slideTravel)
			else
				ContainerWrapper.Position = UDim2.new(0, 12, 0, 8)
			end
			ContainerWrapper.BackgroundTransparency = 1
			ContainerWrapper.Visible = true

			if hadPreviousTab then
				local inTween = TweenService:Create(ContainerWrapper, tabSlideInfo, {
					Position = UDim2.new(0, 12, 0, 8),
				})
				if Tabs[tabIndex] then
					Tabs[tabIndex].SlideTween = inTween
				end
				trackTween(inTween)
				inTween:Play()
			end

			TabText.TextTransparency = 0
			TabText.TextColor3 = Color3.fromRGB(230, 230, 230)

			if hoverTween then
				hoverTween:Cancel()
				hoverTween = nil
			end

			TabBtn.BackgroundColor3 = Solace.TabSelectedColor
			TabBtn.BackgroundTransparency = Solace.TabSelectedTransparency
			TabBtn.BorderSizePixel = 0

			local existingGradient = TabBtn:FindFirstChildOfClass("UIGradient")
			if existingGradient then
				existingGradient:Destroy()
			end

			local tabStroke = TabBtn:FindFirstChild("UIStroke")
			if tabStroke then
				tabStroke.Thickness = 0

				local strokeGradient = tabStroke:FindFirstChild("UIGradient")
				if strokeGradient then
					strokeGradient:Destroy()
				end
			end

			if TabIcon then
				TabIcon.ImageTransparency = 0
				TabIcon.ImageColor3 = Color3.fromRGB(230, 230, 230)
			end

			CurrentTab = tabIndex
			SelectorPosMotor.SetGoal(GetCurrentTabPos(), 6)

			if TabScrollPositions[tabIndex] then
				Container.CanvasPosition = TabScrollPositions[tabIndex]
			else
				Container.CanvasPosition = Vector2.zero
				TabScrollPositions[tabIndex] = Vector2.zero
			end

			scrollConnection = trackConnection(Container:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
				SaveScrollPosition(tabIndex, Container)
			end))

			AnimateTabSliders(tabIndex)
			ApplyTabSearch(SearchTextBox.Text)
		end

		trackConnection(TabBtn.MouseButton1Click:Connect(SelectTab))

		trackConnection(TabBtn.MouseEnter:Connect(function()
			if CurrentTab ~= tabIndex then
				if hoverTween then
					hoverTween:Cancel()
				end
				local tweenInfo = TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				hoverTween = TweenService:Create(TabBtn, tweenInfo, {
					BackgroundColor3 = Solace.TabSelectedColor,
					BackgroundTransparency = 0.82,
				})
				trackTween(hoverTween)
				hoverTween:Play()
			end
		end))

		trackConnection(TabBtn.MouseLeave:Connect(function()
			if CurrentTab ~= tabIndex then
				if hoverTween then
					hoverTween:Cancel()
				end
				local tweenInfo = TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				hoverTween = TweenService:Create(TabBtn, tweenInfo, {
					BackgroundColor3 = Solace.FrameColor,
					BackgroundTransparency = 1,
				})
				trackTween(hoverTween)
				hoverTween:Play()
			end
		end))

		Tabs[tabIndex] = {
			Name = config.Name,
			Button = TabBtn,
			Text = TabText,
			Icon = TabIcon,
			Content = TabContent,
			Elements = {},
			DropdownClosers = {},
			ContainerWrapper = ContainerWrapper,
			Container = Container,
			ContainerListLayout = ContainerListLayout,
			ElementOrder = 0,
			Select = SelectTab,
		}

		if config.Default then
			DefaultTab = tabIndex
		end

		local tabMethods = {}

		local function getElementContainer()
			return Tabs[tabIndex].Container, Tabs[tabIndex].ContainerListLayout
		end

		local function nextElementOrder()
			Tabs[tabIndex].ElementOrder = Tabs[tabIndex].ElementOrder + 1
			return Tabs[tabIndex].ElementOrder
		end

		function tabMethods.Button(config)
			config = applyConfigAliases(config)
			local targetContainer = getElementContainer()
			local currentElementOrder = nextElementOrder()
			local hasDescription = config.Description and config.Description ~= ""
			local frameHeight = 46

			local CollapseEnable = config.CollapseEnable or false
			local CollapseCount = config.CollapseCount or 1
			local CollapseDefault = config.CollapseDefault or false
			local IsCollapsed = not CollapseDefault
			local Icon = config.Icon or ""

			local BtnFrame = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = Solace.FrameTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, frameHeight),
				ZIndex = 1,
				LayoutOrder = currentElementOrder,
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
				FontFace = Solace.CustomFont,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
				AutoButtonColor = false,
			})

			if hasDescription then
				Btn.Position = UDim2.new(0, 0, 0, -8)
				Solace.Instance("TextLabel", {
					Parent = BtnFrame,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -20, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.CustomFont,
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
				local iconAsset = getIconImage(Icon)
				if iconAsset then
					IconImage = Solace.Instance("ImageLabel", {
						Parent = BtnFrame,
						BackgroundTransparency = 1,
						Size = UDim2.new(0, 16, 0, 16),
						Position = UDim2.new(1, -26, 0.5, -8),
						Image = iconAsset,
						ImageColor3 = Color3.fromRGB(180, 180, 180),
						ZIndex = 2,
					})
				end
			end

			local CollapseArrow = nil
			local CollapseGradientLine = nil
			local targetElements = {}
			local collapseCooldown = false
			local collapseCooldownTime = 0.32

			if CollapseEnable then
				local arrowOffset = (Icon ~= "" and IconImage) and -46 or -26

				CollapseArrow = Solace.Instance("ImageLabel", {
					Parent = BtnFrame,
					BackgroundTransparency = 1,
					Size = UDim2.new(0, 16, 0, 16),
					Position = UDim2.new(1, arrowOffset, 0.5, -8),
					Image = "rbxassetid://10709791437",
					ImageColor3 = Color3.fromRGB(180, 180, 180),
					Rotation = CollapseDefault and 90 or 0,
					ZIndex = 1,
				})

				CollapseGradientLine = Solace.Instance("Frame", {
					Parent = BtnFrame,
					BackgroundColor3 = Color3.fromRGB(255, 255, 255),
					Size = UDim2.new(0, 0, 0, 2),
					Position = UDim2.new(0, 5, 1, 0),
					ZIndex = 2,
					Visible = CollapseDefault,
				})

				Solace.Instance("UIGradient", {
					Parent = CollapseGradientLine,
					Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, darkenColor(Solace.AccentColor)),
						ColorSequenceKeypoint.new(0.5, Solace.AccentColor),
						ColorSequenceKeypoint.new(1, darkenColor(Solace.AccentColor)),
					}),
				})

				Btn.Size = UDim2.new(1, -30, 1, 0)

				task.defer(function()
					local currentTab = Tabs[tabIndex]
					local buttonFound = false
					local elementsToHide = 0

					for _, elementData in ipairs(currentTab.Elements) do
						if elementData.Instance == BtnFrame then
							buttonFound = true
						elseif buttonFound and elementsToHide < CollapseCount then
							table.insert(targetElements, elementData.Instance)
							elementsToHide = elementsToHide + 1
							if elementData.Type == "Dropdown" and elementData.Instance.Parent then
								for _, sibling in ipairs(elementData.Instance.Parent:GetChildren()) do
									if
										sibling.Name == "DropFrame"
										and sibling.LayoutOrder == elementData.Instance.LayoutOrder + 1
									then
										table.insert(targetElements, sibling)
										break
									end
								end
							end
						end
					end

					for _, element in ipairs(targetElements) do
						if element and element.Parent and element.Name ~= "DropFrame" then
							element.Visible = CollapseDefault
						end
					end

					if CollapseDefault and CollapseGradientLine then
						CollapseGradientLine.Size = UDim2.new(1, -10, 0, 2)
					end
				end)
			end

			trackConnection(Btn.MouseEnter:Connect(function()
				local tween = TweenService:Create(
					BtnFrame,
					TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{
						BackgroundTransparency = 0.48,
					}
				)
				trackTween(tween)
				tween:Play()
			end))

			trackConnection(Btn.MouseLeave:Connect(function()
				local tween = TweenService:Create(
					BtnFrame,
					TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{
						BackgroundTransparency = Solace.FrameTransparency,
					}
				)
				trackTween(tween)
				tween:Play()
			end))

			trackConnection(Btn.MouseButton1Down:Connect(function()
				local tween1 = TweenService:Create(
					BtnFrame,
					TweenInfo.new(0.14, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{
						BackgroundTransparency = 0.28,
					}
				)
				trackTween(tween1)
				tween1:Play()
			end))

			trackConnection(Btn.MouseButton1Up:Connect(function()
				local tween1 = TweenService:Create(
					BtnFrame,
					TweenInfo.new(0.14, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{
						BackgroundTransparency = 0.48,
					}
				)
				trackTween(tween1)
				tween1:Play()
			end))

			local function toggleCollapseElements()
				if not CollapseEnable or collapseCooldown then
					return
				end

				collapseCooldown = true
				IsCollapsed = not IsCollapsed

				local tween = TweenService:Create(
					CollapseArrow,
					TweenInfo.new(0.4, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{
						Rotation = IsCollapsed and 0 or 90,
					}
				)
				trackTween(tween)
				tween:Play()

				if CollapseGradientLine then
					if not IsCollapsed then
						CollapseGradientLine.Visible = true
						CollapseGradientLine.Size = UDim2.new(0, 0, 0, 2)
						local gradientTween = TweenService:Create(
							CollapseGradientLine,
							TweenInfo.new(0.4, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
							{
								Size = UDim2.new(1, -10, 0, 2),
							}
						)
						trackTween(gradientTween)
						gradientTween:Play()
					else
						local gradientTween = TweenService:Create(
							CollapseGradientLine,
							TweenInfo.new(0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
							{
								Size = UDim2.new(0, 0, 0, 2),
							}
						)
						trackTween(gradientTween)
						gradientTween:Play()
						gradientTween.Completed:Once(function()
							CollapseGradientLine.Visible = false
						end)
					end
				end

				for i, element in ipairs(targetElements) do
					if element and element.Parent then
						local dropdownButton = element:FindFirstChild("DropdownButton")
						if dropdownButton then
							local arrow = dropdownButton:FindFirstChild("Arrow")
							if arrow and arrow.Rotation > 0 then
								local nextElement = targetElements[i + 1]
								if nextElement and nextElement.Name == "DropFrame" and nextElement.Visible then
									nextElement.Visible = false
									nextElement.Size = UDim2.new(1, 0, 0, 0)
									arrow.Rotation = 0
								end
							end
						end

						if element.Name == "DropFrame" then
							element.Visible = false
							element.Size = UDim2.new(1, 0, 0, 0)
						elseif IsCollapsed then
							local closeTween = TweenService:Create(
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
							trackTween(closeTween)
							closeTween:Play()

							closeTween.Completed:Once(function()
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

							local openTween = TweenService:Create(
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
							trackTween(openTween)
							openTween:Play()
						end
					end
				end

				task.delay(collapseCooldownTime, function()
					collapseCooldown = false
				end)
			end

			trackConnection(Btn.MouseButton1Click:Connect(function()
				if CollapseEnable then
					toggleCollapseElements()
				end
				task.spawn(function()
					Solace.SafeCallback(config.Callback)
				end)
			end))

			targetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Button",
				Name = config.Name,
				Instance = BtnFrame,
			}

			table.insert(Tabs[tabIndex].Elements, element)

			return createElementObject(BtnFrame, "Button", config, {})
		end

		function tabMethods.Toggle(config)
			config = applyConfigAliases(config)
			local targetContainer = getElementContainer()
			local currentElementOrder = nextElementOrder()
			local hasDescription = config.Description and config.Description ~= ""
			local frameHeight = 46

			local Toggle = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = Solace.FrameTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, frameHeight),
				ZIndex = 1,
				LayoutOrder = currentElementOrder,
			})

			Solace.Instance("UICorner", {
				Parent = Toggle,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = Toggle,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -60, 1, 0),
				Position = hasDescription and UDim2.new(0, 10, 0, -8) or UDim2.new(0, 10, 0, 0),
				FontFace = Solace.CustomFont,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
				Name = "ToggleText",
			})

			if hasDescription then
				Solace.Instance("TextLabel", {
					Parent = Toggle,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -70, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.CustomFont,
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
				Name = "Rail",
			})

			Solace.Instance("UICorner", {
				Parent = ToggleRail,
				CornerRadius = UDim.new(1, 0),
			})

			Solace.Instance("UIStroke", {
				Parent = ToggleRail,
				Color = Color3.fromRGB(55, 55, 55),
				Thickness = 0,
				Enabled = false,
			})

			local ToggleKnob = Solace.Instance("Frame", {
				Parent = ToggleRail,
				BackgroundColor3 = Color3.fromRGB(180, 180, 180),
				Size = UDim2.new(0, 14, 0, 14),
				Position = UDim2.new(0, 2, 0.5, -7),
				ZIndex = 3,
				BorderSizePixel = 1,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				Name = "Knob",
			})

			Solace.Instance("UICorner", {
				Parent = ToggleKnob,
				CornerRadius = UDim.new(1, 0),
			})

			local State = config.Default and true or false
			Toggle:SetAttribute("State", State)

			local isToggling = false

			local function GetValue()
				return Toggle:GetAttribute("State") == true
			end

			local function UpdateToggle()
				local tweenInfo = TweenInfo.new(0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				local stroke = ToggleRail:FindFirstChild("UIStroke")
				local enabled = GetValue()
				local railTween = TweenService:Create(ToggleRail, tweenInfo, {
					BackgroundColor3 = enabled and Solace.AccentColor or Color3.fromRGB(50, 50, 50),
				})
				local knobTween = TweenService:Create(ToggleKnob, tweenInfo, {
					Position = enabled and UDim2.new(0, 20, 0.5, -7) or UDim2.new(0, 2, 0.5, -7),
					BackgroundColor3 = enabled and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(180, 180, 180),
				})
				if stroke then
					local strokeTween = TweenService:Create(stroke, tweenInfo, {
						Thickness = enabled and 0 or 1,
					})
					trackTween(strokeTween)
					strokeTween:Play()
				end
				trackTween(railTween)
				trackTween(knobTween)
				railTween:Play()
				knobTween:Play()
			end

			local function SetValue(newState)
				newState = newState and true or false
				Toggle:SetAttribute("State", newState)
				UpdateToggle()
				task.spawn(function()
					Solace.SafeCallback(config.Callback, newState)
				end)
			end

			UpdateToggle()
			task.spawn(function()
				Solace.SafeCallback(config.Callback, State)
			end)

			onTap({ ToggleRail, ToggleKnob, Toggle }, function()
				if isToggling then
					return
				end
				isToggling = true
				SetValue(not GetValue())
				task.delay(0.12, function()
					isToggling = false
				end)
			end)

			targetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Toggle",
				Name = config.Name,
				Id = getElementId(config),
				Instance = Toggle,
			}

			table.insert(Tabs[tabIndex].Elements, element)

			table.insert(Solace.SaveableElements, {
				Element = element,
				TabName = Tabs[tabIndex].Name,
				GetValue = GetValue,
				SetValue = SetValue,
			})

			return createElementObject(Toggle, "Toggle", config, {
				SetValue = SetValue,
				GetValue = GetValue,
			})
		end

		function tabMethods.Checkbox(config)
			config = applyConfigAliases(config)
			local targetContainer = getElementContainer()
			local currentElementOrder = nextElementOrder()
			local hasDescription = config.Description and config.Description ~= ""
			local frameHeight = 46

			local Checkbox = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = Solace.FrameTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, frameHeight),
				ZIndex = 1,
				LayoutOrder = currentElementOrder,
			})

			Solace.Instance("UICorner", {
				Parent = Checkbox,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = Checkbox,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -60, 1, 0),
				Position = hasDescription and UDim2.new(0, 10, 0, -8) or UDim2.new(0, 10, 0, 0),
				FontFace = Solace.CustomFont,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
				Name = "CheckboxText",
			})

			if hasDescription then
				Solace.Instance("TextLabel", {
					Parent = Checkbox,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -70, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.CustomFont,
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

			Solace.Instance("UIStroke", {
				Parent = CheckboxBox,
				Color = Color3.fromRGB(55, 55, 55),
				Thickness = 0,
				Enabled = false,
			})

			local CheckIcon = Solace.Instance("ImageLabel", {
				Parent = CheckboxBox,
				BackgroundTransparency = 1,
				Size = UDim2.new(0, 16, 0, 16),
				Position = UDim2.new(0.5, -8, 0.5, -8),
				Image = LucideIcons["check"],
				ImageColor3 = Color3.fromRGB(0, 0, 0),
				ImageTransparency = 1,
				ZIndex = 3,
				Name = "CheckIcon",
			})

			local State = config.Default and true or false
			Checkbox:SetAttribute("State", State)

			local isChecking = false

			local function GetValue()
				return Checkbox:GetAttribute("State") == true
			end

			local function UpdateCheckbox()
				local tweenInfo = TweenInfo.new(0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				local stroke = CheckboxBox:FindFirstChild("UIStroke")
				local checked = GetValue()
				local boxTween = TweenService:Create(CheckboxBox, tweenInfo, {
					BackgroundColor3 = checked and Solace.AccentColor or Color3.fromRGB(50, 50, 50),
				})
				local iconGoal = { ImageTransparency = checked and 0 or 1 }
				if checked then
					iconGoal.ImageColor3 = Color3.fromRGB(255, 255, 255)
				end
				local iconTween = TweenService:Create(CheckIcon, tweenInfo, iconGoal)
				if stroke then
					local strokeTween = TweenService:Create(stroke, tweenInfo, {
						Thickness = checked and 0 or 1,
					})
					trackTween(strokeTween)
					strokeTween:Play()
				end
				trackTween(boxTween)
				trackTween(iconTween)
				boxTween:Play()
				iconTween:Play()
			end

			local function SetValue(newState)
				newState = newState and true or false
				Checkbox:SetAttribute("State", newState)
				UpdateCheckbox()
				task.spawn(function()
					Solace.SafeCallback(config.Callback, newState)
				end)
			end

			UpdateCheckbox()
			task.spawn(function()
				Solace.SafeCallback(config.Callback, State)
			end)

			onTap({ CheckboxBox, CheckIcon, Checkbox }, function()
				if isChecking then
					return
				end
				isChecking = true
				SetValue(not GetValue())
				task.delay(0.12, function()
					isChecking = false
				end)
			end)

			targetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Checkbox",
				Name = config.Name,
				Id = getElementId(config),
				Instance = Checkbox,
			}

			table.insert(Tabs[tabIndex].Elements, element)

			table.insert(Solace.SaveableElements, {
				Element = element,
				TabName = Tabs[tabIndex].Name,
				GetValue = GetValue,
				SetValue = SetValue,
			})

			return createElementObject(Checkbox, "Checkbox", config, {
				SetValue = SetValue,
				GetValue = GetValue,
			})
		end

		function tabMethods.Dropdown(config)
			config = applyConfigAliases(config)
			local targetContainer = getElementContainer()
			local currentElementOrder = nextElementOrder()
			local hasDescription = config.Description and config.Description ~= ""
			local frameHeight = 46

			local Dropdown = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = Solace.FrameTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, frameHeight),
				ZIndex = 1,
				LayoutOrder = currentElementOrder,
			})

			Solace.Instance("UICorner", {
				Parent = Dropdown,
				CornerRadius = UDim.new(0, 16),
			})

			local DropdownButton = Solace.Instance("TextButton", {
				Name = "DropdownButton",
				Parent = Dropdown,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 1, 0),
				FontFace = Solace.CustomFont,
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
				Position = hasDescription and UDim2.new(0, 10, 0, -8) or UDim2.new(0, 10, 0, 0),
				FontFace = Solace.CustomFont,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
			})

			if hasDescription then
				Solace.Instance("TextLabel", {
					Parent = DropdownButton,
					BackgroundTransparency = 1,
					Size = UDim2.new(0.6, -10, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.CustomFont,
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

			local function FormatDisplayText(value)
				if typeof(value) == "table" then
					if #value > 0 then
						local displayText = table.concat(value, ", ")
						return displayText:sub(1, 20) .. (#displayText > 20 and "..." or "")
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
				FontFace = Solace.CustomFont,
				Text = IsMulti and FormatDisplayText(SelectedValues) or FormatDisplayText(SelectedValue),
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
				Name = "Arrow",
			})

			local DropFrame = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = 0.55,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, 0),
				ZIndex = 2,
				LayoutOrder = nextElementOrder(),
				ClipsDescendants = true,
				Visible = false,
				Name = "DropFrame",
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
				BackgroundColor3 = Solace.FrameColor,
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
			local dropdownId = tabIndex .. "_" .. tostring(config.Name or currentElementOrder)

			local function ForceClose()
				if IsOpen then
					IsOpen = false
					DropFrame.Visible = false
					DropFrame.Size = UDim2.new(1, 0, 0, 0)
					Arrow.Rotation = 0
				end
			end
			table.insert(Tabs[tabIndex].DropdownClosers, ForceClose)

			trackConnection(OptionsHolder:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
				if IsOpen and OptionsHolder then
					DropdownScrollPositions[dropdownId] = OptionsHolder.CanvasPosition
				end
			end))

			local function UpdateDropSize()
				local optionHeight = 28
				local paddingBetween = 2
				local paddingTopBottom = 10
				local maxHeight = 150
				local numOptions = #Options

				local calculatedHeight = numOptions * optionHeight
					+ (numOptions > 0 and (numOptions - 1) * paddingBetween + paddingTopBottom or 0)
				local finalHeight = math.min(calculatedHeight, maxHeight)

				local tween = TweenInfo.new(0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

				if IsOpen then
					DropFrame.Visible = true
					DropFrame.Size = UDim2.new(1, 0, 0, 0)

					if DropdownScrollPositions[dropdownId] then
						OptionsHolder.CanvasPosition = DropdownScrollPositions[dropdownId]
					else
						OptionsHolder.CanvasPosition = Vector2.zero
						DropdownScrollPositions[dropdownId] = Vector2.zero
					end

					local tween1 = TweenService:Create(DropFrame, tween, {
						Size = UDim2.new(1, 0, 0, finalHeight),
					})
					trackTween(tween1)
					tween1:Play()

					if #Options > 0 then
						local tween2 = TweenService:Create(Arrow, tween, {
							Rotation = 90,
						})
						trackTween(tween2)
						tween2:Play()
					end
				else
					local tween1 = TweenService:Create(DropFrame, tween, {
						Size = UDim2.new(1, 0, 0, 0),
					})
					trackTween(tween1)
					tween1:Play()

					if #Options > 0 then
						local tween2 = TweenService:Create(Arrow, tween, {
							Rotation = 0,
						})
						trackTween(tween2)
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
					Solace.SafeCallback(config.Callback, value)
				end)
			end

			local function UpdateSelectedText()
				local newText
				if IsMulti then
					newText = FormatDisplayText(SelectedValues)
				else
					newText = FormatDisplayText(SelectedValue)
				end

				Selected.TextTransparency = 1
				Selected.Text = newText

				local tweenInfo = TweenInfo.new(0.38, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				local tween = TweenService:Create(Selected, tweenInfo, {
					TextTransparency = 0,
				})
				trackTween(tween)
				tween:Play()
			end

			local optionItems = {}

			local function SetOptionSelected(option, selected)
				local item = optionItems[option]
				if not item then
					return
				end
				item.Bar.Set(selected)
				local colorTween = TweenService:Create(
					item.Button,
					TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
					{ TextColor3 = selected and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(140, 140, 140) }
				)
				trackTween(colorTween)
				colorTween:Play()
			end

			local function PopulateOptions()
				optionItems = {}
				for _, child in ipairs(OptionsHolder:GetChildren()) do
					if child:IsA("TextButton") or child:IsA("TextLabel") then
						child:Destroy()
					end
				end

				if IsOpen then
					for i, opt in ipairs(Options) do
						local isSelected
						if IsMulti then
							isSelected = table.find(SelectedValues, opt) ~= nil
						else
							isSelected = opt == SelectedValue
						end

						local OptBtn = Solace.Instance("TextButton", {
							Parent = OptionsHolder,
							BackgroundColor3 = Color3.fromRGB(38, 38, 38),
							BackgroundTransparency = 1,
							BorderColor3 = Color3.fromRGB(55, 55, 55),
							BorderSizePixel = 0,
							Size = UDim2.new(1, -4, 0, 28),
							FontFace = Solace.CustomFont,
							Text = tostring(opt),
							TextColor3 = isSelected and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(140, 140, 140),
							TextSize = 14,
							ZIndex = 3,
							AutoButtonColor = false,
							LayoutOrder = i,
						})

						OptBtn.BackgroundTransparency = 1
						OptBtn.TextTransparency = 1

						local fadeInTween =
							TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, 0, false, i * 0.03)
						local tween = TweenService:Create(OptBtn, fadeInTween, {
							BackgroundTransparency = 1,
							TextTransparency = 0,
						})
						trackTween(tween)
						tween:Play()

						Solace.Instance("UICorner", {
							Parent = OptBtn,
							CornerRadius = UDim.new(0, 8),
						})

						local optionBar = createSelectionBar(OptBtn, 0, isSelected, 4)
						optionItems[opt] = { Button = OptBtn, Bar = optionBar }

						local textAnimTween = TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
						OptBtn.TextColor3 = isSelected and Color3.fromRGB(140, 140, 140) or Color3.fromRGB(90, 90, 90)
						local textTween = TweenService:Create(OptBtn, textAnimTween, {
							TextColor3 = isSelected and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(140, 140, 140),
						})
						trackTween(textTween)
						textTween:Play()

						trackConnection(OptBtn.MouseButton1Click:Connect(function()
							if IsMulti then
								local index = table.find(SelectedValues, opt)
								if index then
									table.remove(SelectedValues, index)
								else
									table.insert(SelectedValues, opt)
								end
								SetOptionSelected(opt, index == nil)
								UpdateSelectedText()
								FireCallback()
							elseif opt ~= SelectedValue then
								SetOptionSelected(SelectedValue, false)
								SelectedValue = opt
								SetOptionSelected(opt, true)
								UpdateSelectedText()
								FireCallback()
							end
						end))
					end
				end

				UpdateDropSize()
			end

			if #Options > 0 then
				PopulateOptions()
				FireCallback()
			end

			trackConnection(DropdownButton.MouseButton1Click:Connect(function()
				IsOpen = not IsOpen
				PopulateOptions()
			end))

			local function SetOptions(newOptions)
				Options = newOptions or {}
				if IsMulti then
					SelectedValues = {}
				else
					SelectedValue = Options[1] or "None"
				end

				UpdateSelectedText()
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
					UpdateSelectedText()
				else
					if table.find(Options, value) then
						SelectedValue = value
						UpdateSelectedText()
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

			targetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Dropdown",
				Name = config.Name,
				Id = getElementId(config),
				Instance = Dropdown,
			}

			table.insert(Tabs[tabIndex].Elements, element)

			table.insert(Solace.SaveableElements, {
				Element = element,
				TabName = Tabs[tabIndex].Name,
				GetValue = GetValue,
				SetValue = SetValue,
			})

			return createElementObject(Dropdown, "Dropdown", config, {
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

		function tabMethods.Slider(config)
			config = applyConfigAliases(config)
			local targetContainer = getElementContainer()
			local currentElementOrder = nextElementOrder()
			local hasDescription = config.Description and config.Description ~= ""
			local frameHeight = hasDescription and 54 or 46

			local Slider = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = Solace.FrameTransparency,
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, frameHeight),
				ZIndex = 1,
				LayoutOrder = currentElementOrder,
			})

			Solace.Instance("UICorner", {
				Parent = Slider,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = Slider,
				BackgroundTransparency = 1,
				Size = UDim2.new(0, 120, 0, 16),
				Position = hasDescription and UDim2.new(0, 10, 0, 10) or UDim2.new(0, 10, 0, 15),
				FontFace = Solace.CustomFont,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
			})

			if hasDescription then
				Solace.Instance("TextLabel", {
					Parent = Slider,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -70, 0, 16),
					Position = UDim2.new(0, 10, 0, 28),
					FontFace = Solace.CustomFont,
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
				Position = UDim2.new(1, -205, 0, hasDescription and 16 or 21),
				ZIndex = 2,
				BorderSizePixel = 0,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				Name = "Bar",
			})

			local ValueLabel = Solace.Instance("TextLabel", {
				Parent = Slider,
				BackgroundColor3 = Color3.fromRGB(38, 38, 38),
				BackgroundTransparency = 1,
				Size = UDim2.new(0, 50, 0, 16),
				Position = UDim2.new(1, -60, 0, hasDescription and 10 or 15),
				FontFace = Solace.CustomFont,
				Text = "",
				TextColor3 = Color3.fromRGB(255, 255, 255),
				TextSize = 14,
				TextTransparency = 0,
				TextXAlignment = Enum.TextXAlignment.Center,
				ZIndex = 2,
				BorderSizePixel = 0,
				Name = "ValueLabel",
			})

			Solace.Instance("UICorner", {
				Parent = ValueLabel,
				CornerRadius = UDim.new(0, 8),
			})

			Solace.Instance("UIStroke", {
				Parent = ValueLabel,
				Color = Color3.fromRGB(55, 55, 55),
				Thickness = 0,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			})

			local FillBar = Solace.Instance("Frame", {
				Parent = SliderBar,
				BackgroundColor3 = Solace.AccentColor,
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
				Name = "Knob",
			})

			Solace.Instance("UICorner", {
				Parent = SliderKnob,
				CornerRadius = UDim.new(0, 3),
			})

			Solace.RegisterSliderElement(Slider)

			local SliderButton = Solace.Instance("TextButton", {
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

			local isDraggingSlider = false
			local activeSliderInput = nil

			local scrollContainer = Slider.Parent
			if scrollContainer and not scrollContainer:IsA("ScrollingFrame") then
				scrollContainer = scrollContainer.Parent
				if scrollContainer and not scrollContainer:IsA("ScrollingFrame") then
					scrollContainer = scrollContainer.Parent
				end
			end

			local function FormatValue(value)
				local formattedValue
				local rounding = Slider:GetAttribute("Rounding")
				local suffix = Slider:GetAttribute("Suffix") or ""
				if rounding <= 0 then
					formattedValue = tostring(math.floor(value + 0.5))
				else
					local mult = 10 ^ rounding
					formattedValue = tostring(math.floor(value * mult + 0.5) / mult)
				end

				if suffix ~= "" then
					formattedValue = formattedValue .. suffix
				end

				return formattedValue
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

			local function ApplyValue(value, fireCallback)
				local min = Slider:GetAttribute("Min")
				local max = Slider:GetAttribute("Max")
				Slider:SetAttribute("Value", value)
				local relativePos = max ~= min and math.clamp((value - min) / (max - min), 0, 1) or 0
				FillBar.Size = UDim2.new(relativePos, 0, 1, 0)
				SliderKnob.Position = UDim2.new(relativePos, 0, 0.5, 0)
				ValueLabel.Text = FormatValue(value)
				ValueLabel.TextTransparency = 0
				if fireCallback then
					task.spawn(function()
						Solace.SafeCallback(config.Callback, value)
					end)
				end
			end

			local function UpdateSlider(pos)
				local barSize = SliderBar.AbsoluteSize.X
				if barSize <= 0 then
					return
				end
				local relativePos = math.clamp((pos - SliderBar.AbsolutePosition.X) / barSize, 0, 1)
				local min = Slider:GetAttribute("Min")
				local max = Slider:GetAttribute("Max")
				local value = RoundValue(min + (max - min) * relativePos)
				ApplyValue(value, value ~= Slider:GetAttribute("Value"))
			end

			trackConnection(SliderButton.InputBegan:Connect(function(input)
				if
					input.UserInputType == Enum.UserInputType.Touch
					or input.UserInputType == Enum.UserInputType.MouseButton1
				then
					if isDraggingSlider or (Solace.CurrentActiveSlider and Solace.CurrentActiveSlider ~= Slider) then
						return
					end

					isDraggingSlider = true
					activeSliderInput = input
					Solace.CurrentActiveSlider = Slider

					if scrollContainer and scrollContainer:IsA("ScrollingFrame") then
						scrollContainer.ScrollingEnabled = false
					end

					for _, sliderElement in ipairs(Solace.SliderElements) do
						if sliderElement ~= Slider then
							local otherSliderButton = sliderElement:FindFirstChild("Bar")
								and sliderElement.Bar:FindFirstChild("TextButton")
							if otherSliderButton then
								otherSliderButton.Active = false
							end
						end
					end

					UpdateSlider(input.Position.X)

					SliderKnob.Size = UDim2.new(0, 7, 0, 18)
				end
			end))

			trackConnection(SliderButton.MouseEnter:Connect(function()
				if not Solace.CurrentActiveSlider then
					SliderKnob.Size = UDim2.new(0, 7, 0, 18)
				end
			end))

			trackConnection(SliderButton.MouseLeave:Connect(function()
				if not Solace.CurrentActiveSlider then
					SliderKnob.Size = UDim2.new(0, 5, 0, 14)
				end
			end))

			trackConnection(UserInputService.InputChanged:Connect(function(input)
				if not isDraggingSlider or not activeSliderInput then
					return
				end
				local usingTouch = activeSliderInput.UserInputType == Enum.UserInputType.Touch
				if
					(usingTouch and input == activeSliderInput)
					or (not usingTouch and input.UserInputType == Enum.UserInputType.MouseMovement)
				then
					UpdateSlider(input.Position.X)
				end
			end))

			trackConnection(UserInputService.InputEnded:Connect(function(input)
				if
					input.UserInputType == Enum.UserInputType.Touch
					or input.UserInputType == Enum.UserInputType.MouseButton1
				then
					if
						isDraggingSlider
						and (input == activeSliderInput or input.UserInputType == Enum.UserInputType.MouseButton1)
						and (
							input.UserInputType ~= Enum.UserInputType.MouseButton1
							or activeSliderInput.UserInputType == Enum.UserInputType.MouseButton1
						)
					then
						isDraggingSlider = false
						activeSliderInput = nil
						Solace.CurrentActiveSlider = nil

						if scrollContainer and scrollContainer:IsA("ScrollingFrame") then
							scrollContainer.ScrollingEnabled = true
						end

						for _, sliderElement in ipairs(Solace.SliderElements) do
							local otherSliderButton = sliderElement:FindFirstChild("Bar")
								and sliderElement.Bar:FindFirstChild("TextButton")
							if otherSliderButton then
								otherSliderButton.Active = true
							end
						end

						SliderKnob.Size = UDim2.new(0, 5, 0, 14)
					end
				end
			end))

			local function SetValue(newValue)
				ApplyValue(RoundValue(tonumber(newValue) or Slider:GetAttribute("Min")), true)
			end

			local function GetValue()
				return Slider:GetAttribute("Value") or 0
			end

			SetValue(Value)
			targetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Slider",
				Name = config.Name,
				Id = getElementId(config),
				Instance = Slider,
			}

			table.insert(Tabs[tabIndex].Elements, element)

			table.insert(Solace.SaveableElements, {
				Element = element,
				TabName = Tabs[tabIndex].Name,
				GetValue = GetValue,
				SetValue = SetValue,
			})

			return createElementObject(Slider, "Slider", config, {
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

		function tabMethods.Input(config)
			config = applyConfigAliases(config)
			local targetContainer = getElementContainer()
			local currentElementOrder = nextElementOrder()
			local hasDescription = config.Description and config.Description ~= ""
			local frameHeight = 46

			local Input = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = Solace.FrameTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, frameHeight),
				ZIndex = 1,
				LayoutOrder = currentElementOrder,
			})

			Solace.Instance("UICorner", {
				Parent = Input,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = Input,
				BackgroundTransparency = 1,
				Size = UDim2.new(0.5, 0, 1, 0),
				Position = hasDescription and UDim2.new(0, 10, 0, -8) or UDim2.new(0, 10, 0, 0),
				FontFace = Solace.CustomFont,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
			})

			if hasDescription then
				Solace.Instance("TextLabel", {
					Parent = Input,
					BackgroundTransparency = 1,
					Size = UDim2.new(0.5, -10, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.CustomFont,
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
			local hasIcon = config.Icon and config.Icon ~= ""
			local iconOffset = 0

			local TextBoxFrame = Solace.Instance("Frame", {
				Parent = Input,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = 0.55,
				BorderSizePixel = 0,
				Size = UDim2.new(0, 150, 0, 34),
				Position = UDim2.new(1, -162, 0.5, -17),
				ZIndex = 3,
			})

			Solace.Instance("UICorner", {
				Parent = TextBoxFrame,
				CornerRadius = UDim.new(0, 8),
			})

			local InputAccentBar = Solace.Instance("Frame", {
				Parent = TextBoxFrame,
				BackgroundColor3 = Color3.fromRGB(255, 255, 255),
				BackgroundTransparency = 0.3,
				BorderSizePixel = 0,
				Size = UDim2.new(1, -8, 0, 2),
				Position = UDim2.new(0, 4, 1, -4),
				ZIndex = 4,
			})

			Solace.Instance("UIGradient", {
				Parent = InputAccentBar,
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, darkenColor(Solace.AccentColor)),
					ColorSequenceKeypoint.new(0.5, Solace.AccentColor),
					ColorSequenceKeypoint.new(1, darkenColor(Solace.AccentColor)),
				}),
			})

			if hasIcon then
				local resolvedIcon = getIconImage(config.Icon)
				if resolvedIcon then
					Solace.Instance("ImageLabel", {
						Parent = TextBoxFrame,
						BackgroundTransparency = 1,
						Size = UDim2.new(0, 16, 0, 16),
						Position = UDim2.new(0, 6, 0.5, -8),
						Image = resolvedIcon,
						ImageColor3 = config.IconColor or Color3.fromRGB(180, 180, 180),
						ZIndex = 5,
					})
					iconOffset = 22
				end
			end

			local TextBox = Solace.Instance("TextBox", {
				Parent = TextBoxFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -14 - iconOffset, 1, -6),
				Position = UDim2.new(0, 8 + iconOffset, 0, 3),
				FontFace = Solace.CustomFont,
				Text = tostring(config.Default or ""),
				PlaceholderText = config.Placeholder or (IsNumeric and "Number here" or "Text here"),
				PlaceholderColor3 = Color3.fromRGB(160, 160, 160),
				TextColor3 = Color3.fromRGB(255, 255, 255),
				TextSize = 12,
				TextScaled = false,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = hasIcon and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center,
				ClearTextOnFocus = false,
				ClipsDescendants = true,
				ZIndex = 4,
			})

			local MaxLength = 100

			local function FilterNumericInput(text)
				if not IsNumeric then
					return text
				end

				local filtered = string.gsub(text, "[^%d%.%-]", "")

				local _, decimalCount = string.gsub(filtered, "%.", "")
				if decimalCount > 1 then
					local firstDecimal = string.find(filtered, "%.")
					filtered = string.sub(filtered, 1, firstDecimal)
						.. string.gsub(string.sub(filtered, firstDecimal + 1), "%.", "")
				end

				if string.find(filtered, "%-") then
					local hasNegative = string.sub(filtered, 1, 1) == "-"
					filtered = string.gsub(filtered, "%-", "")
					if hasNegative then
						filtered = "-" .. filtered
					end
				end

				return filtered
			end

			local function CheckTextBounds()
				local currentText = TextBox.Text

				if IsNumeric then
					currentText = FilterNumericInput(currentText)
				end

				if #currentText > MaxLength then
					currentText = string.sub(currentText, 1, MaxLength)
				end

				if currentText ~= TextBox.Text then
					TextBox.Text = currentText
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
					Solace.SafeCallback(config.Callback, value)
				end)
			end

			trackConnection(TextBox:GetPropertyChangedSignal("Text"):Connect(function()
				local before = TextBox.Text
				CheckTextBounds()
				if not Finished and TextBox.Text == before then
					UpdateInput()
				end
			end))

			trackConnection(TextBox.FocusLost:Connect(function(enterPressed)
				if Finished and enterPressed then
					UpdateInput()
				end
			end))

			trackConnection(TextBox.InputBegan:Connect(function(input)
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

			local function SetValue(newValue)
				local text = tostring(newValue)
				if IsNumeric then
					text = FilterNumericInput(text)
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

			targetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Input",
				Name = config.Name,
				Id = getElementId(config),
				Instance = Input,
			}

			table.insert(Tabs[tabIndex].Elements, element)

			table.insert(Solace.SaveableElements, {
				Element = element,
				TabName = Tabs[tabIndex].Name,
				GetValue = GetInputValue,
				SetValue = SetValue,
				IsAutoLoadInput = config.IsAutoLoadInput,
			})

			return createElementObject(Input, "Input", config, {
				SetValue = SetValue,
				GetValue = GetInputValue,
			})
		end

		function tabMethods.Keybind(config)
			config = applyConfigAliases(config)
			local targetContainer = getElementContainer()
			local currentElementOrder = nextElementOrder()
			local hasDescription = config.Description and config.Description ~= ""
			local frameHeight = 46

			local KeybindFrame = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = Solace.FrameTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, frameHeight),
				ZIndex = 1,
				LayoutOrder = currentElementOrder,
			})

			Solace.Instance("UICorner", {
				Parent = KeybindFrame,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = KeybindFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -120, 0, 16),
				Position = hasDescription and UDim2.new(0, 10, 0, 8) or UDim2.new(0, 10, 0, 15),
				FontFace = Solace.CustomFont,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
			})

			if hasDescription then
				Solace.Instance("TextLabel", {
					Parent = KeybindFrame,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -120, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.CustomFont,
					Text = config.Description,
					TextColor3 = Color3.fromRGB(140, 140, 140),
					TextSize = 12,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextWrapped = false,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 2,
				})
			end

			local KeyDisplayNames = {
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

			local function FormatKeyName(keyName)
				if not keyName or keyName == "" or keyName == "None" then
					return "None"
				end
				return KeyDisplayNames[keyName] or keyName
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
						local ok, keyCode = pcall(function()
							return Enum.KeyCode[candidate]
						end)
						if ok and keyCode then
							return keyCode.Name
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
				BackgroundColor3 = Solace.FrameColor,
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

			local KeyAccentBar = Solace.Instance("Frame", {
				Parent = KeyPill,
				BackgroundColor3 = Color3.fromRGB(255, 255, 255),
				BackgroundTransparency = 0.3,
				BorderSizePixel = 0,
				Size = UDim2.new(1, -8, 0, 2),
				Position = UDim2.new(0, 4, 1, -4),
				ZIndex = 4,
			})

			Solace.Instance("UIGradient", {
				Parent = KeyAccentBar,
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, darkenColor(Solace.AccentColor)),
					ColorSequenceKeypoint.new(0.5, Solace.AccentColor),
					ColorSequenceKeypoint.new(1, darkenColor(Solace.AccentColor)),
				}),
			})

			local KeyLabel = Solace.Instance("TextLabel", {
				Parent = KeyPill,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -8, 1, -4),
				Position = UDim2.new(0, 4, 0, 0),
				FontFace = Solace.CustomFont,
				Text = FormatKeyName(CurrentKey),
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
				KeyLabel.Text = FormatKeyName(CurrentKey)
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

					local keyName = nil
					if input.UserInputType == Enum.UserInputType.Keyboard then
						if input.KeyCode ~= Enum.KeyCode.Unknown then
							keyName = input.KeyCode.Name
						end
					elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
						keyName = "MouseButton1"
					elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
						keyName = "MouseButton2"
					elseif input.UserInputType == Enum.UserInputType.MouseButton3 then
						keyName = "MouseButton3"
					end

					if keyName then
						CurrentKey = keyName
						StopListening()
						if not HoldMode then
							task.spawn(function()
								Solace.SafeCallback(config.Callback, CurrentKey)
							end)
						end
						if config.ChangedCallback then
							task.spawn(function()
								Solace.SafeCallback(config.ChangedCallback, CurrentKey)
							end)
						end
					end
				end)
				trackConnection(ListeningConnection)
			end

			trackConnection(KeyButton.MouseButton1Click:Connect(function()
				StartListening()
			end))

			trackConnection(KeyButton.MouseEnter:Connect(function()
				if not IsListening then
					local tween = TweenService:Create(
						KeyPill,
						TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
						{ BackgroundTransparency = 0.4 }
					)
					trackTween(tween)
					tween:Play()
				end
			end))

			trackConnection(KeyButton.MouseLeave:Connect(function()
				if not IsListening then
					local tween = TweenService:Create(
						KeyPill,
						TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
						{ BackgroundTransparency = 0.55 }
					)
					trackTween(tween)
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

			trackConnection(UserInputService.InputBegan:Connect(function(input, gameProcessed)
				if IsListening or gameProcessed then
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
						Solace.SafeCallback(config.Callback, true)
					end)
				else
					task.spawn(function()
						Solace.SafeCallback(config.Callback, CurrentKey)
					end)
				end
			end))

			trackConnection(UserInputService.InputEnded:Connect(function(input)
				if not HoldMode or not IsHolding then
					return
				end
				if KeyMatches(input) then
					IsHolding = false
					task.spawn(function()
						Solace.SafeCallback(config.Callback, false)
					end)
				end
			end))

			local function SetValue(newKey)
				CurrentKey = ResolveDefault(newKey)
				if not IsListening then
					KeyLabel.Text = FormatKeyName(CurrentKey)
					KeyLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
				end
			end

			local function GetValue()
				return CurrentKey
			end

			targetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Keybind",
				Name = config.Name,
				Id = getElementId(config),
				Instance = KeybindFrame,
			}

			table.insert(Tabs[tabIndex].Elements, element)

			table.insert(Solace.SaveableElements, {
				Element = element,
				TabName = Tabs[tabIndex].Name,
				GetValue = GetValue,
				SetValue = SetValue,
			})

			return createElementObject(KeybindFrame, "Keybind", config, {
				SetValue = SetValue,
				GetValue = GetValue,
				SetKey = SetValue,
				GetKey = GetValue,
			})
		end

		function tabMethods.ColorPicker(config)
			config = applyConfigAliases(config)
			local targetContainer = getElementContainer()
			local currentElementOrder = nextElementOrder()
			local hasDescription = config.Description and config.Description ~= ""
			local frameHeight = 46

			local CurrentColor = parseColor(config.Default) or Color3.fromRGB(255, 255, 255)
			local HasTransparency = config.Transparency ~= nil
			local CurrentTransparency = HasTransparency and math.clamp(tonumber(config.Transparency) or 0, 0, 1) or nil

			local PickerFrame = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = Solace.FrameTransparency,
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, frameHeight),
				ZIndex = 1,
				LayoutOrder = currentElementOrder,
			})

			Solace.Instance("UICorner", {
				Parent = PickerFrame,
				CornerRadius = UDim.new(0, 16),
			})

			Solace.Instance("TextLabel", {
				Parent = PickerFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -60, 1, 0),
				Position = hasDescription and UDim2.new(0, 10, 0, -8) or UDim2.new(0, 10, 0, 0),
				FontFace = Solace.CustomFont,
				Text = config.Name,
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 2,
			})

			if hasDescription then
				Solace.Instance("TextLabel", {
					Parent = PickerFrame,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, -70, 0, 12),
					Position = UDim2.new(0, 10, 0, 24),
					FontFace = Solace.CustomFont,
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
					Image = CHECKER_IMAGE,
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

			local function ApplyValue(color, transparency, fireCallback)
				CurrentColor = color
				if HasTransparency then
					CurrentTransparency = math.clamp(tonumber(transparency) or CurrentTransparency or 0, 0, 1)
				end
				Swatch.BackgroundColor3 = CurrentColor
				Swatch.BackgroundTransparency = CurrentTransparency or 0
				if fireCallback then
					local color3, alpha = CurrentColor, CurrentTransparency
					task.spawn(function()
						Solace.SafeCallback(config.Callback, color3, alpha)
					end)
				end
			end

			local dialogOpen = false

			local function OpenDialog()
				if dialogOpen then
					return
				end
				dialogOpen = true

				local hue, sat, vib = CurrentColor:ToHSV()
				local alpha = CurrentTransparency or 0
				local dialogConnections = {}
				local dragMode = nil

				local function track(connection)
					table.insert(dialogConnections, connection)
					return trackConnection(connection)
				end

				local padding = 14
				local top = 34
				local mapSize = Vector2.new(160, 158)
				local barHeight = 192
				local hueX = 180
				local alphaX = 200
				local inputsX = HasTransparency and 226 or 206
				local fieldWidth = 128
				local fieldHeight = 32
				local previewY = top + mapSize.Y + 10
				local buttonsY = top + barHeight + 12
				local contentWidth = inputsX + fieldWidth
				local contentHeight = buttonsY + 34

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
					BackgroundColor3 = Solace.MainFrameColor,
					BackgroundTransparency = Solace.UITransparency,
					BorderSizePixel = 0,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.new(0, contentWidth + padding * 2, 0, contentHeight + padding * 2),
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
					FontFace = Solace.CustomFontBold,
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

				local SatVibMap = Solace.Instance("ImageLabel", {
					Parent = Content,
					Position = UDim2.new(0, 0, 0, top),
					Size = UDim2.fromOffset(mapSize.X, mapSize.Y),
					Image = SATURATION_MAP_IMAGE,
					BorderSizePixel = 0,
					ZIndex = 203,
				})
				Solace.Instance("UICorner", { Parent = SatVibMap, CornerRadius = UDim.new(0, 8) })
				local MapKnob = CreateKnob(SatVibMap)

				local hueKeypoints = {}
				for index = 0, 10 do
					table.insert(hueKeypoints, ColorSequenceKeypoint.new(index / 10, Color3.fromHSV(index / 10, 1, 1)))
				end
				local HueBar = Solace.Instance("Frame", {
					Parent = Content,
					BackgroundColor3 = Color3.fromRGB(255, 255, 255),
					BorderSizePixel = 0,
					Position = UDim2.new(0, hueX, 0, top),
					Size = UDim2.fromOffset(6, barHeight),
					ZIndex = 203,
				})
				Solace.Instance("UICorner", { Parent = HueBar, CornerRadius = UDim.new(1, 0) })
				Solace.Instance(
					"UIGradient",
					{ Parent = HueBar, Color = ColorSequence.new(hueKeypoints), Rotation = 90 }
				)
				local HueKnob = CreateKnob(HueBar)

				local AlphaBar, AlphaFill, AlphaKnob
				if HasTransparency then
					AlphaBar = Solace.Instance("Frame", {
						Parent = Content,
						BackgroundTransparency = 1,
						Position = UDim2.new(0, alphaX, 0, top),
						Size = UDim2.fromOffset(6, barHeight),
						ZIndex = 203,
					})
					local alphaChecker = Solace.Instance("ImageLabel", {
						Parent = AlphaBar,
						BackgroundTransparency = 1,
						Size = UDim2.new(1, 0, 1, 0),
						Image = CHECKER_IMAGE,
						ImageTransparency = 0.45,
						ScaleType = Enum.ScaleType.Tile,
						TileSize = UDim2.fromOffset(40, 40),
						ZIndex = 203,
					})
					Solace.Instance("UICorner", { Parent = alphaChecker, CornerRadius = UDim.new(1, 0) })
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
						Position = UDim2.new(0, x, 0, previewY),
						Size = UDim2.fromOffset(75, 24),
						Image = CHECKER_IMAGE,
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
					Position = UDim2.new(0, inputsX, 0, top),
					Size = UDim2.fromOffset(fieldWidth, barHeight),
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
						BackgroundColor3 = Solace.FrameColor,
						BackgroundTransparency = 0.55,
						BorderSizePixel = 0,
						Size = UDim2.fromOffset(fieldWidth, fieldHeight),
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
							ColorSequenceKeypoint.new(0, darkenColor(Solace.AccentColor)),
							ColorSequenceKeypoint.new(0.5, Solace.AccentColor),
							ColorSequenceKeypoint.new(1, darkenColor(Solace.AccentColor)),
						}),
					})
					Solace.Instance("TextLabel", {
						Parent = field,
						BackgroundTransparency = 1,
						AnchorPoint = Vector2.new(1, 0),
						Position = UDim2.new(1, -8, 0, 0),
						Size = UDim2.new(0, 40, 1, -2),
						FontFace = Solace.CustomFont,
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
						FontFace = Solace.CustomFont,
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
					SatVibMap.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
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
					for _, connection in ipairs(dialogConnections) do
						if connection.Connected then
							connection:Disconnect()
						end
					end
					Overlay:Destroy()
					dialogOpen = false
				end

				local function PointerPosition(input)
					local inset = GuiService:GetGuiInset()
					return Vector2.new(input.Position.X + inset.X, input.Position.Y + inset.Y)
				end

				local function RelativePosition(guiObject, input)
					local position = PointerPosition(input)
					local relative = (position - guiObject.AbsolutePosition) / guiObject.AbsoluteSize
					return math.clamp(relative.X, 0, 1), math.clamp(relative.Y, 0, 1)
				end

				local function UpdateFromPointer(input)
					if dragMode == "SatVib" then
						local x, y = RelativePosition(SatVibMap, input)
						sat, vib = x, 1 - y
					elseif dragMode == "Hue" then
						local _, y = RelativePosition(HueBar, input)
						hue = y
					elseif dragMode == "Alpha" then
						local _, y = RelativePosition(AlphaBar, input)
						alpha = 1 - y
					end
					UpdateDialog()
				end

				local function BindDrag(guiObject, mode)
					track(guiObject.InputBegan:Connect(function(input)
						if
							input.UserInputType == Enum.UserInputType.MouseButton1
							or input.UserInputType == Enum.UserInputType.Touch
						then
							dragMode = mode
							UpdateFromPointer(input)
						end
					end))
				end

				BindDrag(SatVibMap, "SatVib")
				BindDrag(HueBar, "Hue")
				if AlphaBar then
					BindDrag(AlphaBar, "Alpha")
				end

				track(UserInputService.InputChanged:Connect(function(input)
					if
						dragMode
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
						dragMode = nil
					end
				end))

				track(HexField.FocusLost:Connect(function(enterPressed)
					if enterPressed then
						local color = parseColor(HexField.Text)
						if color then
							hue, sat, vib = color:ToHSV()
						end
					end
					UpdateDialog()
				end))

				for _, channel in ipairs({ { RedField, "R" }, { GreenField, "G" }, { BlueField, "B" } }) do
					track(channel[1].FocusLost:Connect(function(enterPressed)
						if enterPressed then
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
					track(AlphaField.FocusLost:Connect(function(enterPressed)
						if enterPressed then
							local opacity = math.clamp(tonumber((AlphaField.Text:gsub("%%", ""))) or 0, 0, 100)
							alpha = 1 - opacity / 100
						end
						UpdateDialog()
					end))
				end

				local Buttons = Solace.Instance("Frame", {
					Parent = Content,
					BackgroundTransparency = 1,
					Position = UDim2.new(0, 0, 0, buttonsY),
					Size = UDim2.new(1, 0, 0, 34),
					ZIndex = 202,
				})

				local function CreateDialogButton(text, position, primary, callback)
					local button = Solace.Instance("TextButton", {
						Parent = Buttons,
						BackgroundColor3 = primary and Solace.AccentColor or Solace.FrameColor,
						BackgroundTransparency = primary and 0.14 or 0.55,
						BorderSizePixel = 0,
						Position = position,
						Size = UDim2.new(0.5, -3, 1, 0),
						FontFace = Solace.CustomFont,
						Text = text,
						TextColor3 = Color3.fromRGB(240, 240, 240),
						TextSize = 14,
						AutoButtonColor = false,
						ZIndex = 203,
					})
					Solace.Instance("UICorner", { Parent = button, CornerRadius = UDim.new(0, 7) })
					track(button.MouseButton1Click:Connect(callback))
				end

				CreateDialogButton("Cancel", UDim2.new(0, 0, 0, 0), false, CloseDialog)
				CreateDialogButton("Apply", UDim2.new(0.5, 3, 0, 0), true, function()
					ApplyValue(Color3.fromHSV(hue, sat, vib), alpha, true)
					CloseDialog()
				end)

				UpdateDialog()
				playOpenAnimation(Dialog)
			end

			trackConnection(Swatch.MouseButton1Click:Connect(OpenDialog))

			local function SetValue(value, transparency)
				local color = parseColor(value)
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
				Solace.SafeCallback(config.Callback, CurrentColor, CurrentTransparency)
			end)

			targetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "ColorPicker",
				Name = config.Name,
				Id = getElementId(config),
				Instance = PickerFrame,
			}

			table.insert(Tabs[tabIndex].Elements, element)

			table.insert(Solace.SaveableElements, {
				Element = element,
				TabName = Tabs[tabIndex].Name,
				GetValue = function()
					return { Color = "#" .. CurrentColor:ToHex(), Transparency = CurrentTransparency }
				end,
				SetValue = SetValue,
			})

			return createElementObject(PickerFrame, "ColorPicker", config, {
				SetValue = SetValue,
				GetValue = GetValue,
			})
		end

		tabMethods.Colorpicker = tabMethods.ColorPicker

		function tabMethods.Label(config)
			config = applyConfigAliases(config)
			local targetContainer = getElementContainer()
			local currentElementOrder = nextElementOrder()

			local LabelFrame = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = Solace.FrameTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, 40),
				ZIndex = 1,
				LayoutOrder = currentElementOrder,
			})

			Solace.Instance("UICorner", {
				Parent = LabelFrame,
				CornerRadius = UDim.new(0, 16),
			})

			local iconOffset = 0
			if config.Icon then
				local resolvedIcon = getIconImage(config.Icon)
				if resolvedIcon then
					Solace.Instance("ImageLabel", {
						Parent = LabelFrame,
						BackgroundTransparency = 1,
						Size = UDim2.new(0, 18, 0, 18),
						Position = UDim2.new(0, 10, 0.5, -9),
						Image = resolvedIcon,
						ImageColor3 = Color3.fromRGB(180, 180, 180),
						ZIndex = 2,
					})
					iconOffset = 33
				end
			end

			local LabelText = Solace.Instance("TextLabel", {
				Parent = LabelFrame,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -20 - iconOffset, 1, 0),
				Position = UDim2.new(0, 10 + iconOffset, 0, 0),
				FontFace = Solace.CustomFont,
				Text = config.Name or "Label",
				TextColor3 = Color3.fromRGB(240, 240, 240),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 2,
			})

			local function SetText(newText)
				LabelText.Text = tostring(newText)
			end

			targetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Label",
				Name = config.Name or "Label",
				Instance = LabelFrame,
			}

			table.insert(Tabs[tabIndex].Elements, element)

			local function GetText()
				return LabelText.Text
			end

			return createElementObject(LabelFrame, "Label", config, {
				SetValue = SetText,
				GetValue = GetText,
				SetText = SetText,
				GetText = GetText,
			})
		end

		function tabMethods.Section(config)
			config = applyConfigAliases(config)
			local targetContainer = getElementContainer()
			local currentElementOrder = nextElementOrder()

			local Section = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Color3.fromRGB(255, 255, 255),
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 26),
				ZIndex = 2,
				LayoutOrder = currentElementOrder,
				BorderSizePixel = 0,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				Name = "Section",
			})

			local iconOffset = 0
			local SectionIcon = nil
			if config.Icon then
				local resolvedIcon = getIconImage(config.Icon)
				if resolvedIcon then
					local useGradient = config.IconGradient and config.IconGradient.Enabled
					SectionIcon = Solace.Instance("ImageLabel", {
						Parent = Section,
						BackgroundTransparency = 1,
						Size = UDim2.new(0, 20, 0, 20),
						Position = config.Center and UDim2.new(0.5, -40, 0.5, -10) or UDim2.new(0, 0, 0.5, -10),
						Image = resolvedIcon,
						ImageColor3 = useGradient and Color3.fromRGB(255, 255, 255)
							or (config.IconColor or Color3.fromRGB(255, 255, 255)),
						ZIndex = 2,
					})

					if useGradient then
						Solace.Instance("UIGradient", {
							Parent = SectionIcon,
							Color = config.IconGradient.Color or ColorSequence.new({
								ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
								ColorSequenceKeypoint.new(1, Color3.fromRGB(0, 0, 255)),
							}),
							Rotation = config.IconGradient.Rotation or 0,
						})
					end
					iconOffset = config.Center and 0 or 25
				end
			end

			local SectionLabel = Solace.Instance("TextLabel", {
				Parent = Section,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -20 - iconOffset, 1, 0),
				Position = config.Center and UDim2.new(0, 10, 0, 0) or UDim2.new(0, iconOffset, 0, 0),
				FontFace = Solace.CustomFontBold,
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

			targetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Section",
				Name = config.Name,
				Instance = Section,
			}

			table.insert(Tabs[tabIndex].Elements, element)

			return createElementObject(Section, "Section", config, {})
		end

		function tabMethods.Paragraph(config)
			config = applyConfigAliases(config)
			local targetContainer = getElementContainer()
			local currentElementOrder = nextElementOrder()
			local formatText = config.FormatText or false

			local function ProcessLineBreaks(text)
				return string.gsub(text, " / ", "\n")
			end

			local function ProcessTextFormatting(text)
				if not formatText then
					return text
				end
				text = string.gsub(text, "%*%*(.-)%*%*", '<font color="rgb(255, 255, 255)"><b>%1</b></font>')
				text = string.gsub(text, "%*(.-)%*", "<i>%1</i>")
				text = string.gsub(text, "__(.-)__", "<u>%1</u>")
				text = string.gsub(text, "~~(.-)~~", "<s>%1</s>")
				return text
			end

			local ParagraphFrame = Solace.Instance("Frame", {
				Parent = targetContainer,
				BackgroundColor3 = Solace.FrameColor,
				BackgroundTransparency = Solace.FrameTransparency,
				BorderColor3 = Color3.fromRGB(55, 55, 55),
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				ZIndex = 1,
				LayoutOrder = currentElementOrder,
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
				FontFace = Solace.CustomFontBold,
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
				FontFace = Solace.CustomFont,
				Text = ProcessTextFormatting(ProcessLineBreaks(config.Description or config.Content or "Content")),
				TextColor3 = Color3.fromRGB(140, 140, 140),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextWrapped = true,
				TextTruncate = Enum.TextTruncate.None,
				AutomaticSize = Enum.AutomaticSize.Y,
				RichText = formatText,
				ZIndex = 2,
			})

			Solace.Instance("UIPadding", {
				Parent = ParagraphFrame,
				PaddingBottom = UDim.new(0, 10),
			})

			local function SetTitle(newTitle)
				TitleLabel.Text = tostring(newTitle)
			end

			local function SetContent(newContent)
				Content.Text = ProcessTextFormatting(ProcessLineBreaks(tostring(newContent)))
			end

			targetContainer.CanvasPosition = Vector2.zero

			local element = {
				Type = "Paragraph",
				Name = config.Name or config.Title or "Paragraph",
				Instance = ParagraphFrame,
			}

			table.insert(Tabs[tabIndex].Elements, element)

			return createElementObject(ParagraphFrame, "Paragraph", config, {
				SetName = SetTitle,
				SetDescription = SetContent,
				SetTitle = SetTitle,
				SetContent = SetContent,
			})
		end

		if config.Name and string.lower(config.Name) == "settings" then
			tabMethods.Section({
				Name = "Configuration",
			})

			local function hasConfig(name)
				return name ~= nil and name ~= "" and table.find(Solace.SavedConfigs, name) ~= nil
			end

			local configNameInput = tabMethods.Input({
				Name = "Config Name",
				Placeholder = "Enter Name",
				Default = Solace.CurrentConfig,
				Callback = function(text)
					Solace.CurrentConfig = text
				end,
			})

			Solace.RefreshConfigList()

			local autoLoadButton
			local configListDropdown = tabMethods.Dropdown({
				Name = "Saved Configs",
				Options = Solace.SavedConfigs,
				Default = Solace.SavedConfigs[1] or "",
				Callback = function(selected)
					configNameInput.SetValue(selected)
					Solace.CurrentConfig = selected
				end,
			})

			local function saveCurrentConfig()
				local success, result = Solace.SaveConfig(Solace.CurrentConfig)
				if success then
					configListDropdown.SetOptions(Solace.SavedConfigs)
					configListDropdown.SetValue(Solace.CurrentConfig)
				else
					print("Could not save config: " .. tostring(result))
				end
			end

			tabMethods.Button({
				Name = "Save New Config",
				Callback = function()
					if hasConfig(Solace.CurrentConfig) then
						print("Config '" .. Solace.CurrentConfig .. "' already exists. Use 'Overwrite Config' instead")
						return
					end
					saveCurrentConfig()
				end,
			})

			tabMethods.Button({
				Name = "Load Config",
				Callback = function()
					local success, result = Solace.LoadConfig(Solace.CurrentConfig)
					if not success then
						print("Could not load config: " .. tostring(result))
					end
				end,
			})

			tabMethods.Button({
				Name = "Overwrite Config",
				Callback = function()
					if not hasConfig(Solace.CurrentConfig) then
						print("Select an existing config to overwrite")
						return
					end
					saveCurrentConfig()
				end,
			})

			tabMethods.Button({
				Name = "Delete Config",
				Callback = function()
					local deletedConfigName = Solace.CurrentConfig
					if not hasConfig(deletedConfigName) then
						print("Select an existing config to delete")
						return
					end

					local success, result = Solace.DeleteConfig(deletedConfigName)
					if not success then
						print("Could not delete config: " .. tostring(result))
						return
					end

					if Solace.AutoLoadConfig == deletedConfigName then
						Solace.AutoLoadConfig = ""
						Solace.AutoLoadEnabled = false
						Solace.SaveAutoLoadSettings()
						autoLoadButton.SetName("Startup Config: None")
					end

					configListDropdown.SetOptions(Solace.SavedConfigs)
					local nextConfig = Solace.SavedConfigs[1] or ""
					configNameInput.SetValue(nextConfig)
					Solace.CurrentConfig = nextConfig
				end,
			})

			if Solace.AutoLoadConfig ~= "" and not hasConfig(Solace.AutoLoadConfig) then
				Solace.AutoLoadConfig = ""
				Solace.AutoLoadEnabled = false
				Solace.SaveAutoLoadSettings()
			end

			autoLoadButton = tabMethods.Button({
				Name = "Startup Config: " .. (Solace.AutoLoadConfig ~= "" and Solace.AutoLoadConfig or "None"),
				Callback = function()
					if not hasConfig(Solace.CurrentConfig) then
						print("Select an existing config to load on startup")
						return
					end
					Solace.AutoLoadConfig = Solace.CurrentConfig
					Solace.AutoLoadEnabled = true
					Solace.SaveAutoLoadSettings()
					autoLoadButton.SetName("Startup Config: " .. Solace.CurrentConfig)
				end,
			})

			tabMethods.Toggle({
				Name = "Hide Identity",
				Default = Solace.PrivacyEnabled,
				Callback = function(state)
					Solace.PrivacyEnabled = state
					Solace.SavePrivacySettings()
					UpdatePrivacyDisplay()
				end,
			})

			tabMethods.Section({
				Name = "Interface",
			})

			tabMethods.Slider({
				Name = "UI Scale",
				Min = 75,
				Max = 125,
				Default = Solace.UIScale * 100,
				Rounding = 0,
				Suffix = "%",
				Callback = function(value)
					Solace.UIScale = value / 100
					local scaleTweenInfo = TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
					local scaleTween = TweenService:Create(MainUIScale, scaleTweenInfo, {
						Scale = Solace.UIScale,
					})
					trackTween(scaleTween)
					scaleTween:Play()
					Solace.SaveUIScaleSettings()
				end,
			})

			tabMethods.Button({
				Name = "Unload UI",
				Callback = function()
					Window.Destroy()
				end,
			})

			Solace.SetSaveExclusions({
				"Config Name",
				"Saved Configs",
				"Hide Identity",
				"UI Scale",
			})
		end

		local addMethodNames = {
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

		for elementName, methodName in pairs(addMethodNames) do
			local createElement = tabMethods[elementName]
			tabMethods[methodName] = function(id, options)
				if type(id) == "table" then
					options = id
					id = nil
				end
				options = table.clone(options or {})
				options.Name = options.Name or options.Title
				options.Id = options.Id or id

				local changeListeners = {}
				local userCallback = options.Callback
				options.Callback = function(...)
					if userCallback then
						userCallback(...)
					end
					for _, listener in ipairs(changeListeners) do
						Solace.SafeCallback(listener, ...)
					end
				end

				local element = createElement(options)
				if element then
					element.OnChanged = function(first, listener)
						if first ~= element then
							listener = first
						end
						if type(listener) == "function" then
							table.insert(changeListeners, listener)
						end
					end
					if options.Id then
						Solace.Options[tostring(options.Id)] = element
					end
				end
				return element
			end
		end

		for name, fn in pairs(tabMethods) do
			tabMethods[name] = allowColonCall(tabMethods, fn)
		end

		return tabMethods
	end

	local function SelectDefaultTab()
		if CurrentTab ~= nil then
			return
		end

		local targetTabIndex = nil

		if DefaultTab ~= nil and Tabs[DefaultTab] then
			targetTabIndex = DefaultTab
		else
			for idx in pairs(Tabs) do
				if targetTabIndex == nil or idx < targetTabIndex then
					targetTabIndex = idx
				end
			end
		end

		if targetTabIndex and Tabs[targetTabIndex] then
			task.spawn(function()
				task.wait()
				Tabs[targetTabIndex].Select()
			end)
		end
	end

	task.spawn(function()
		task.wait(0.01)
		SelectDefaultTab()
	end)

	if Solace.AutoLoadEnabled and Solace.AutoLoadConfig ~= "" then
		task.spawn(function()
			local elapsed = 0
			repeat
				task.wait(0.1)
				elapsed = elapsed + 0.1
			until #Solace.SaveableElements > 0 or elapsed >= 10
			if #Solace.SaveableElements > 0 then
				task.wait(0.2)
				Solace.LoadConfig(Solace.AutoLoadConfig)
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
		Window[name] = allowColonCall(Window, fn)
	end

	return Window
end)

Solace.CreateWindow = Solace.Create

for name, fn in pairs(Solace) do
	if type(fn) == "function" then
		Solace[name] = allowColonCall(Solace, fn)
	end
end

getgenv().SolaceInstance = Solace

return Solace
