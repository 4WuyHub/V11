--============================================================
-- ALCHEMY AUTOMATION ULTIMATE
-- TAKE PILL V9 - RECOVERY UI CYCLE / RECIPE SUCCESS REPORT
--============================================================
-- CORRECTED RECIPE LIBRARY + BATCH ENGINE
--
-- FEATURES
--   • 6-slot recipe editor
--   • 1000 recipe slots
--   • Reliable recipe-number inputs
--   • Save / overwrite
--   • Load
--   • Delete
--   • Recipe import/export
--   • Craft Pills method
--   • Hire Alchemist method
--   • Both methods send recipe herb counts
--   • Strict sequential batch processing
--   • Missing recipe = STOP, never silently skip
--   • Failed recipe = STOP
--   • Repeat batch optional
--   • Craft history
--   • Furnace timeout
--   • Auto Perfect Rhythm
--   • Auto Take Pill
--   • 2-second post-animation delay
--   • Actual Take Pill recovery UI cycle
--   • Recipe-based successful Take Pill console report
--   • Live recovery status and recovery counter
--
--============================================================


--============================================================
-- SERVICES
--============================================================

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer


--============================================================
-- SETTINGS
--============================================================

local MASTER_ENABLED = false
local AUTO_CRAFT = false
local AUTO_PERFECT = true
local AUTO_TAKE_PILL = true

local BATCH_RUNNING = false
local BATCH_REPEAT = false

local ACTION_TIMEOUT = 30
local PILL_TIMER_TIMEOUT = 800
local TIMER_POLL = 0.10

local TARGET_DELAY = 0.9
local PERFECT_WINDOW = 0.15

local PILL_WAIT_TIME = 5

local MAX_RECIPES = 1000
local MAX_HISTORY = 200

local DATA_FOLDER = "AlchemyAutomationUltimate"
local RECIPE_FILE = DATA_FOLDER .. "/recipes.json"
local HISTORY_FILE = DATA_FOLDER .. "/history.json"


--============================================================
-- CRAFT METHOD
--============================================================

local CRAFT_METHOD = "Craft Pills"

local CRAFT_METHODS = {
    "Craft Pills",
    "Hire Alchemist"
}


--============================================================
-- CURRENT RECIPE EDITOR
--============================================================

local SelectedHerbs = {
    "None",
    "None",
    "None",
    "None",
    "None",
    "None"
}


--============================================================
-- RECIPE DATABASE
--============================================================

local Recipes = {}
local RecipeNames = {}

local CraftHistory = {}

local LastCraftedRecipe = nil
local CurrentRecipeNumber = nil

local BatchStart = 1
local BatchEnd = 1
local BatchCurrent = nil

local CraftRunning = false
local LastPillTakenTime = nil

local CurrentState = "Idle"

--============================================================
-- V9 TAKE PILL RECOVERY / REPORT STATE
--============================================================
local RecoveryState = "NORMAL"
local RecoveryCycle = 0
local RecoveryAttempts = 0
local RecoveryLastRecipe = nil
local RecoveryLastAction = "None"
local RecoveryLastUI = "Unknown"

local TakePillSuccessByRecipe = {}
local TakePillSuccessTotal = 0
local TakePillSuccessBatch = 0


--============================================================
-- FILESYSTEM
--============================================================

local FS = {
    Available = false,
    Folder = false
}


local function DetectFilesystem()

    local HasBasic =
        type(writefile) == "function"
        and type(readfile) == "function"
        and type(isfile) == "function"

    if HasBasic then
        FS.Available = true
    end

    if FS.Available
        and type(makefolder) == "function"
    then

        pcall(function()

            if not isfolder(DATA_FOLDER) then
                makefolder(DATA_FOLDER)
            end

        end)

    end

end


DetectFilesystem()


--============================================================
-- FILE HELPERS
--============================================================

local function SaveText(Path, Text)

    if not FS.Available then
        return false
    end

    local Success =
        pcall(function()

            if type(makefolder) == "function" then

                pcall(function()

                    if not isfolder(DATA_FOLDER) then
                        makefolder(DATA_FOLDER)
                    end

                end)

            end

            writefile(Path, Text)

        end)

    if not Success then
        return false
    end

    -- Verify the file really contains the text we just wrote.
    local Verify
    local ReadSuccess =
        pcall(function()
            Verify = readfile(Path)
        end)

    if not ReadSuccess or Verify ~= Text then
        return false
    end

    return true
end


local function LoadText(Path)

    if not FS.Available then
        return nil
    end

    local Exists = false

    pcall(function()
        Exists = isfile(Path)
    end)

    if not Exists then
        return nil
    end

    local Result

    local Success =
        pcall(function()
            Result = readfile(Path)
        end)

    if Success then
        return Result
    end

    return nil
end


--============================================================
-- JSON
--============================================================

local function EncodeJSON(Data)

    local Success, Result =
        pcall(function()
            return HttpService:JSONEncode(Data)
        end)

    if Success then
        return Result
    end

    return nil
end


local function DecodeJSON(Text)

    if not Text or Text == "" then
        return nil
    end

    local Success, Result =
        pcall(function()
            return HttpService:JSONDecode(Text)
        end)

    if Success then
        return Result
    end

    return nil
end


--============================================================
-- RECIPE NORMALIZATION
--============================================================

local function NormalizeRecipe(Data)

    local Result = {
        "None",
        "None",
        "None",
        "None",
        "None",
        "None"
    }

    if type(Data) ~= "table" then
        return Result
    end

    for Slot = 1, 6 do

        local Value = Data[Slot]

        if type(Value) == "string"
            and Value ~= ""
        then

            Result[Slot] = Value

        else

            Result[Slot] = "None"

        end

    end

    return Result
end


--============================================================
-- SAVE RECIPES
--============================================================

local function SaveRecipes()

    local Payload = {
        Version = 3,
        SavedAt = os.time(),
        Recipes = Recipes
    }

    local JSON = EncodeJSON(Payload)

    if not JSON then
        return false
    end

    return SaveText(
        RECIPE_FILE,
        JSON
    )
end


--============================================================
-- LOAD RECIPES
--============================================================

local function LoadRecipes()

    local Text = LoadText(RECIPE_FILE)

    if not Text then
        return false
    end

    local Data = DecodeJSON(Text)

    if type(Data) ~= "table" then
        return false
    end

    local StoredRecipes = Data.Recipes

    if type(StoredRecipes) ~= "table" then
        return false
    end

    Recipes = {}

    for Key, Recipe in pairs(StoredRecipes) do

        local Number = tonumber(Key)

        if Number then

            Number = math.floor(Number)

            if Number >= 1
                and Number <= MAX_RECIPES
            then

                Recipes[Number] =
                    NormalizeRecipe(Recipe)

            end

        end

    end

    return true
end


--============================================================
-- SAVE HISTORY
--============================================================

local function SaveHistory()

    local Payload = {
        Version = 2,
        SavedAt = os.time(),
        History = CraftHistory
    }

    local JSON = EncodeJSON(Payload)

    if not JSON then
        return false
    end

    return SaveText(
        HISTORY_FILE,
        JSON
    )
end


--============================================================
-- LOAD HISTORY
--============================================================

local function LoadHistory()

    local Text = LoadText(HISTORY_FILE)

    if not Text then
        return false
    end

    local Data = DecodeJSON(Text)

    if type(Data) ~= "table" then
        return false
    end

    if type(Data.History) ~= "table" then
        return false
    end

    CraftHistory = Data.History

    return true
end


LoadRecipes()
LoadHistory()


--============================================================
-- HISTORY
--============================================================

local function AddHistory(
    RecipeNumber,
    Success,
    Reason
)

    local Entry = {

        Recipe = RecipeNumber,

        Success = Success,

        Reason = Reason or "",

        Method = CRAFT_METHOD,

        Time = os.time(),

        Timestamp =
            os.date(
                "%Y-%m-%d %H:%M:%S"
            )

    }

    table.insert(
        CraftHistory,
        1,
        Entry
    )

    while #CraftHistory > MAX_HISTORY do

        table.remove(
            CraftHistory
        )

    end

    LastCraftedRecipe =
        RecipeNumber

    SaveHistory()

end


--============================================================
-- WINDUI
--============================================================

local WindUI
local WindUILoadError

-- Delta can occasionally return HTTP 400/timeout when requesting
-- the large WindUI build from GitHub raw. Try several equivalent
-- official/CDN locations before giving up.
local WindUISources = {
    {
        Name = "GitHub tag",
        URL = "https://raw.githubusercontent.com/Footagesus/WindUI/refs/tags/1.6.66/dist/main.lua"
    },
    {
        Name = "GitHub raw",
        URL = "https://raw.githubusercontent.com/Footagesus/WindUI/v1.6.66/dist/main.lua"
    },
    {
        Name = "jsDelivr CDN",
        URL = "https://cdn.jsdelivr.net/gh/Footagesus/WindUI@1.6.66/dist/main.lua"
    },
    {
        Name = "GitHub main",
        URL = "https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua"
    }
}

local function TryLoadWindUI(source)
    local ok, result = pcall(function()
        local sourceCode = game:HttpGet(source.URL)

        if type(sourceCode) ~= "string" or #sourceCode < 1000 then
            error("invalid/empty response (" .. tostring(#(sourceCode or "")) .. " bytes)")
        end

        local loader, compileError = loadstring(sourceCode)

        if not loader then
            error("loadstring failed: " .. tostring(compileError))
        end

        return loader()
    end)

    if ok and result then
        return true, result
    end

    return false, result
end

for _, source in ipairs(WindUISources) do
    if WindUI then
        break
    end

    local ok, result = TryLoadWindUI(source)

    if ok then
        WindUI = result
        print("[Alchemy Ultimate] WindUI loaded from " .. source.Name)
    else
        WindUILoadError = result
        warn(
            "[Alchemy Ultimate] WindUI failed from "
            .. source.Name
            .. ": ",
            tostring(result)
        )
        task.wait(0.25)
    end
end

if not WindUI then
    error(
        "[Alchemy Ultimate] WindUI could not be loaded from any source. "
        .. "Last error: "
        .. tostring(WindUILoadError)
    )
end


-- WINDOW
--============================================================

local Window =
    WindUI:CreateWindow({

        Title =
            "Alchemy Automation Ultimate",

        Folder =
            "AlchemyAutomationUltimate",

        Icon =
            "solar:flask-bold-duotone",

        OpenButton = {

            Title =
                "Open Alchemy",

            Enabled =
                true,

            Draggable =
                true

        },

        Topbar = {

            Height =
                44,

            ButtonsType =
                "Mac",

            -- Keep the standard WindUI topbar controls enabled.
            -- The floating OpenButton below is used to restore the
            -- window after it is minimized.
            DisableTopbar =
                false

        }

    })


--============================================================
-- TABS
--============================================================

local AutomationTab =
    Window:Tab({

        Title = "Automation",

        Icon = "solar:play-circle-bold"

    })


local RecipeTab =
    Window:Tab({

        Title = "Recipe Library",

        Icon = "solar:book-bold"

    })


local BatchTab =
    Window:Tab({

        Title = "Batch Craft",

        Icon = "solar:layers-bold"

    })


local HistoryTab =
    Window:Tab({

        Title = "History",

        Icon = "solar:history-bold"

    })


local ImportTab =
    Window:Tab({

        Title = "Import / Export",

        Icon = "solar:transfer-horizontal-bold"

    })


--============================================================
-- STATUS
--============================================================

local StatusSection =
    AutomationTab:Section({

        Title = "Automation Status"

    })


local StatusText =
    StatusSection:Paragraph({

        Title = "Status",

        Text = "Idle"

    })


local function SetState(State)

    CurrentState = State

    pcall(function()

        StatusText:Set({

            Title = "Status",

            Text = tostring(CurrentState)

        })

    end)

end


local RecoveryStatusText =
    StatusSection:Paragraph({

        Title = "Take Pill Recovery",

        Text = "State: NORMAL\nCycle: 0\nRecovery Attempts: 0\nRecipe: None\nUI: Unknown\nLast Action: None\nSuccess: 0"

    })

local function UpdateRecoveryUI()

    pcall(function()

        local RecipeText = RecoveryLastRecipe and tostring(RecoveryLastRecipe) or "None"
        local PerRecipe = RecoveryLastRecipe and (TakePillSuccessByRecipe[RecoveryLastRecipe] or 0) or 0

        RecoveryStatusText:Set({

            Title = "Take Pill Recovery",

            Text =
                "State: " .. tostring(RecoveryState)
                .. "\nCycle: " .. tostring(RecoveryCycle)
                .. "\nRecovery Attempts: " .. tostring(RecoveryAttempts)
                .. "\nRecipe: " .. RecipeText
                .. "\nUI: " .. tostring(RecoveryLastUI)
                .. "\nLast Action: " .. tostring(RecoveryLastAction)
                .. "\nRecipe Success: " .. tostring(PerRecipe)
                .. "\nTotal Success: " .. tostring(TakePillSuccessTotal)

        })

    end)

end


local function SetRecoveryState(State, RecipeNumber, UIState, Action)

    RecoveryState = State or RecoveryState
    RecoveryLastRecipe = RecipeNumber or RecoveryLastRecipe
    RecoveryLastUI = UIState or RecoveryLastUI
    RecoveryLastAction = Action or RecoveryLastAction
    UpdateRecoveryUI()

end


local function ReportTakePillSuccess(RecipeNumber, WasRecovery)

    RecipeNumber = tonumber(RecipeNumber)
    if not RecipeNumber then
        return
    end

    TakePillSuccessByRecipe[RecipeNumber] =
        (TakePillSuccessByRecipe[RecipeNumber] or 0) + 1

    TakePillSuccessTotal += 1
    TakePillSuccessBatch += 1

    local Count = TakePillSuccessByRecipe[RecipeNumber]
    local RecoveryText = WasRecovery and " | RECOVERED" or ""

    print("[Alchemy V9] [Take Pill] Recipe " .. tostring(RecipeNumber)
        .. " | SUCCESS | Recipe Count: " .. tostring(Count)
        .. " | Total: " .. tostring(TakePillSuccessTotal)
        .. RecoveryText)

    if Count == 1 then
        print("[Alchemy V9] [Take Pill Report] Recipe " .. tostring(RecipeNumber) .. " successfully taken for the first time.")
    end

    UpdateRecoveryUI()

end


local RuntimeStatus =
    StatusSection:Paragraph({

        Title = "Runtime",

        Text = "Loading..."

    })


local function CountRecipes()

    local Count = 0

    for _ in pairs(Recipes) do
        Count += 1
    end

    return Count
end


local function UpdateRuntimeStatus()

    local BatchText = "Idle"

    if BATCH_RUNNING then

        BatchText =
            tostring(
                BatchCurrent or "?"
            )
            ..
            " / "
            ..
            tostring(
                BatchEnd
            )

    end

    pcall(function()

        RuntimeStatus:Set({

            Title = "Runtime",

            Text =
                "Recipes: "
                ..
                tostring(
                    CountRecipes()
                )
                ..
                "\nLast Recipe: "
                ..
                tostring(
                    LastCraftedRecipe
                    or
                    "None"
                )
                ..
                "\nMethod: "
                ..
                tostring(
                    CRAFT_METHOD
                )
                ..
                "\nBatch: "
                ..
                BatchText

        })

    end)

end


--============================================================
-- CLIENT ALCHEMY REFERENCES
--============================================================

local PlayerGui =
    LocalPlayer:WaitForChild(
        "PlayerGui"
    )


local ScreenGui =
    PlayerGui:WaitForChild(
        "ScreenGui"
    )


local Alchemy =
    ScreenGui:WaitForChild(
        "Alchemy"
    )


local SelectionFrame =
    Alchemy:WaitForChild(
        "SelectionFrame"
    )


local WaitFrame =
    Alchemy:WaitForChild(
        "WaitFrame"
    )


local Minigame =
    Alchemy:WaitForChild(
        "Minigame"
    )


local Remotes =
    ReplicatedStorage:WaitForChild(
        "Remotes"
    )


local Clicked =
    Remotes:WaitForChild(
        "Clicked"
    )


local AlchemyRemote =
    Remotes:WaitForChild(
        "Alchemy"
    )


local Modules =
    ReplicatedStorage:WaitForChild(
        "Modules"
    )


local Minigames =
    Modules:WaitForChild(
        "Minigames"
    )


local RhythmModule =
    Minigames:WaitForChild(
        "Rhythm"
    )


local Rhythm =
    require(
        RhythmModule
    )


--============================================================
-- HERB DATA
--============================================================

local HerbData

local DataFolder =
    Modules:FindFirstChild(
        "Data"
    )


if DataFolder then

    local HerbsModule =
        DataFolder:FindFirstChild(
            "Herbs"
        )

    if HerbsModule then

        pcall(function()

            HerbData =
                require(
                    HerbsModule
                )

        end)

    end

end


--============================================================
-- HERB LIST
--============================================================

local function BuildHerbList()

    local Results = {
        "None"
    }

    if not HerbData then
        return Results
    end

    local Names = {}

    for Name in pairs(HerbData) do

        if type(Name) == "string" then

            table.insert(
                Names,
                Name
            )

        end

    end

    table.sort(Names)

    for _, Name in ipairs(Names) do

        table.insert(
            Results,
            Name
        )

    end

    return Results
end


local HerbList =
    BuildHerbList()


--============================================================
-- RECIPE NUMBERS
--============================================================

local function GetRecipeNumbers()

    local Numbers = {}

    for Number in pairs(Recipes) do

        local N =
            tonumber(Number)

        if N then

            table.insert(
                Numbers,
                math.floor(N)
            )

        end

    end

    table.sort(Numbers)

    return Numbers
end


local function RefreshRecipeNames()

    RecipeNames = {}

    for _, Number in ipairs(
        GetRecipeNumbers()
    ) do

        table.insert(
            RecipeNames,
            tostring(Number)
        )

    end

end


RefreshRecipeNames()


--============================================================
-- HERB COUNTS
--============================================================

local function BuildHerbCountsFromRecipe(
    Recipe
)

    local Counts = {}

    for Slot = 1, 6 do

        local Herb =
            Recipe[Slot]

        if Herb
            and Herb ~= "None"
        then

            Counts[Herb] =
                (
                    Counts[Herb]
                    or
                    0
                )
                + 1

        end

    end

    return Counts
end


--============================================================
-- RECIPE VALIDATION
--============================================================

local function RecipeIsValid(
    Recipe
)

    if type(Recipe) ~= "table" then
        return false
    end

    for Slot = 1, 6 do

        local Herb =
            Recipe[Slot]

        if not Herb
            or Herb == ""
            or Herb == "None"
        then

            return false

        end

    end

    return true
end


--============================================================
-- LOAD RECIPE
--============================================================

local function LoadRecipeIntoEditor(
    Number
)

    Number =
        tonumber(Number)

    if not Number then
        return false
    end

    Number =
        math.floor(Number)

    local Recipe =
        Recipes[Number]

    if not Recipe then

        SetState(
            "Recipe "
            ..
            tostring(Number)
            ..
            " does not exist."
        )

        return false
    end

    for Slot = 1, 6 do

        SelectedHerbs[Slot] =
            Recipe[Slot]

    end

    CurrentRecipeNumber =
        Number

    SetState(
        "Loaded Recipe "
        ..
        tostring(Number)
    )

    return true
end


--============================================================
-- RECIPE LIBRARY
--============================================================

local EditorSection =
    RecipeTab:Section({

        Title =
            "6 Herb Recipe Editor"

    })


--============================================================
-- SIX HERB SLOTS
--============================================================

local SlotDropdowns = {}


for Slot = 1, 6 do

    local SlotNumber =
        Slot

    SlotDropdowns[Slot] =
        EditorSection:Dropdown({

            Title =
                "Slot "
                ..
                tostring(SlotNumber),

            Values =
                HerbList,

            Value =
                "None",

            Callback =
                function(Value)

                    if type(Value)
                        == "table"
                    then

                        Value =
                            Value[1]

                    end

                    SelectedHerbs[
                        SlotNumber
                    ] =
                        Value
                        or
                        "None"

                    SetState(
                        "Slot "
                        ..
                        tostring(
                            SlotNumber
                        )
                        ..
                        " = "
                        ..
                        tostring(
                            SelectedHerbs[
                                SlotNumber
                            ]
                        )
                    )

                end

        })

end


--============================================================
-- SAVE NUMBER
-- IMPORTANT:
-- Use Callback directly instead of relying on OnChanged.
--============================================================

local PendingSaveNumber = nil


local SaveNumberInput =
    EditorSection:Input({

        Title =
            "Recipe Number",

        Desc =
            "Enter the recipe number to save.",

        Placeholder =
            "Example: 1",

        Callback =
            function(Value)

                local Number =
                    tonumber(
                        tostring(
                            Value
                            or
                            ""
                        )
                    )

                if Number then

                    PendingSaveNumber =
                        math.floor(Number)

                else

                    PendingSaveNumber =
                        nil

                end

            end

    })


--============================================================
-- SAVE / OVERWRITE
-- IMPORTANT:
-- WindUI Input elements expose their live text through .Value.
-- Read that value again when the button is pressed so saving
-- never depends on a stale callback value.
--============================================================

local function GetRecipeNumberFromInput(Input, Pending)

    local Raw

    pcall(function()
        Raw = Input.Value
    end)

    local Number =
        tonumber(
            tostring(
                Raw
                or
                ""
            )
        )

    if Number then
        return math.floor(Number)
    end

    if Pending then
        return math.floor(Pending)
    end

    return nil
end


--============================================================
-- SAVE / OVERWRITE
--============================================================

EditorSection:Button({

    Title =
        "Save / Overwrite Recipe",

    Icon =
        "save",

    Callback =
        function()

            local Number =
                GetRecipeNumberFromInput(
                    SaveNumberInput,
                    PendingSaveNumber
                )

            if not Number then

                WindUI:Notify({

                    Title =
                        "Recipe Manager",

                    Content =
                        "Enter a valid Recipe Number first.",

                    Duration =
                        3

                })

                return
            end

            if Number < 1
                or Number > MAX_RECIPES
            then

                WindUI:Notify({

                    Title =
                        "Recipe Manager",

                    Content =
                        "Recipe number must be between 1 and "
                        ..
                        tostring(
                            MAX_RECIPES
                        )
                        ..
                        ".",

                    Duration =
                        3

                })

                return
            end

            if not RecipeIsValid(
                SelectedHerbs
            )
            then

                WindUI:Notify({

                    Title =
                        "Recipe Manager",

                    Content =
                        "All 6 herb slots must be filled.",

                    Duration =
                        3

                })

                return
            end

            local Copy = {}

            for Slot = 1, 6 do

                Copy[Slot] =
                    SelectedHerbs[Slot]

            end

            Recipes[Number] =
                Copy

            CurrentRecipeNumber =
                Number

            RefreshRecipeNames()

            local Saved =
                SaveRecipes()

            UpdateRuntimeStatus()

            if not Saved then

                SetState(
                    "Recipe "
                    ..
                    tostring(Number)
                    ..
                    " changed in memory, but file save failed."
                )

                WindUI:Notify({

                    Title =
                        "Recipe Save Failed",

                    Content =
                        "Recipe "
                        ..
                        tostring(Number)
                        ..
                        " was changed in memory, but the recipe file could not be verified.",

                    Duration =
                        5

                })

                return
            end

            SetState(
                "Recipe "
                ..
                tostring(Number)
                ..
                " saved."
            )

            WindUI:Notify({

                Title =
                    "Recipe Saved",

                Content =
                    "Recipe "
                    ..
                    tostring(Number)
                    ..
                    " overwritten and verified successfully.",

                Duration =
                    3

            })

        end

})


--============================================================
-- CLEAR EDITOR
--============================================================

EditorSection:Button({

    Title =
        "Clear Editor",

    Icon =
        "trash",

    Callback =
        function()

            for Slot = 1, 6 do

                SelectedHerbs[Slot] =
                    "None"

                pcall(function()

                    SlotDropdowns[
                        Slot
                    ]:Select(
                        "None"
                    )

                end)

            end

            CurrentRecipeNumber =
                nil

            SetState(
                "Recipe editor cleared."
            )

        end

})


--============================================================
-- LOAD NUMBER
--============================================================

local PendingLoadNumber = nil


local LoadNumberInput =
    EditorSection:Input({

        Title =
            "Load Recipe Number",

        Desc =
            "Enter the recipe number to load.",

        Placeholder =
            "Example: 36",

        Callback =
            function(Value)

                local Number =
                    tonumber(
                        tostring(
                            Value
                            or
                            ""
                        )
                    )

                if Number then

                    PendingLoadNumber =
                        math.floor(Number)

                else

                    PendingLoadNumber =
                        nil

                end

            end

    })


EditorSection:Button({

    Title =
        "Load Recipe",

    Icon =
        "folder-open",

    Callback =
        function()

            local Number =
                GetRecipeNumberFromInput(
                    LoadNumberInput,
                    PendingLoadNumber
                )

            if not Number then

                WindUI:Notify({

                    Title =
                        "Recipe Manager",

                    Content =
                        "Enter a Recipe Number first.",

                    Duration =
                        3

                })

                return
            end

            if LoadRecipeIntoEditor(
                Number
            )
            then

                for Slot = 1, 6 do

                    pcall(function()

                        SlotDropdowns[
                            Slot
                        ]:Select(
                            SelectedHerbs[
                                Slot
                            ]
                        )

                    end)

                end

                WindUI:Notify({

                    Title =
                        "Recipe Loaded",

                    Content =
                        "Recipe "
                        ..
                        tostring(Number)
                        ..
                        " loaded.",

                    Duration =
                        2

                })

            end

        end

})


--============================================================
-- DELETE
--============================================================

local PendingDeleteNumber = nil


local DeleteNumberInput =
    EditorSection:Input({

        Title =
            "Delete Recipe Number",

        Desc =
            "Enter the recipe number to delete.",

        Placeholder =
            "Example: 100",

        Callback =
            function(Value)

                local Number =
                    tonumber(
                        tostring(
                            Value
                            or
                            ""
                        )
                    )

                if Number then

                    PendingDeleteNumber =
                        math.floor(Number)

                else

                    PendingDeleteNumber =
                        nil

                end

            end

    })


EditorSection:Button({

    Title =
        "Delete Recipe",

    Icon =
        "trash",

    Callback =
        function()

            local Number =
                PendingDeleteNumber

            if not Number then

                WindUI:Notify({

                    Title =
                        "Recipe Manager",

                    Content =
                        "Enter a Recipe Number first.",

                    Duration =
                        3

                })

                return
            end

            if Recipes[Number] then

                Recipes[Number] =
                    nil

                if CurrentRecipeNumber
                    == Number
                then

                    CurrentRecipeNumber =
                        nil

                end

                RefreshRecipeNames()

                SaveRecipes()

                UpdateRuntimeStatus()

                WindUI:Notify({

                    Title =
                        "Recipe Deleted",

                    Content =
                        "Recipe "
                        ..
                        tostring(Number)
                        ..
                        " deleted.",

                    Duration =
                        2

                })

            else

                WindUI:Notify({

                    Title =
                        "Recipe Manager",

                    Content =
                        "Recipe "
                        ..
                        tostring(Number)
                        ..
                        " does not exist.",

                    Duration =
                        3

                })

            end

        end

})


--============================================================
-- CRAFT METHOD
--============================================================

local MethodSection =
    RecipeTab:Section({

        Title =
            "Craft Method"

    })


MethodSection:Dropdown({

    Title =
        "Craft Method",

    Values =
        CRAFT_METHODS,

    Value =
        "Craft Pills",

    Callback =
        function(Value)

            if type(Value)
                == "table"
            then

                Value =
                    Value[1]

            end

            if Value == "Hire Alchemist"
                or
                Value == "Craft Pills"
            then

                CRAFT_METHOD =
                    Value

                SetState(
                    "Craft method: "
                    ..
                    CRAFT_METHOD
                )

                UpdateRuntimeStatus()

            end

        end

})


MethodSection:Paragraph({

    Title =
        "Methods",

    Text =
        "Craft Pills:\n"
        ..
        "Remote action = craft\n\n"
        ..
        "Hire Alchemist:\n"
        ..
        "Remote action = alchemist\n\n"
        ..
        "Both methods use the 6 herbs from the selected recipe."

})


--============================================================
-- CRAFT ENGINE
--============================================================

local LastCraftResult = nil


--============================================================
-- SERVER CRAFT RESULT
--============================================================

AlchemyRemote.OnClientEvent:Connect(
    function(
        Action,
        Result
    )

        if Action ~= "craft" then
            return
        end

        LastCraftResult =
            Result

        if Result == "Success" then

            SetState(
                "Craft accepted."
            )

        elseif Result == "Fail" then

            SetState(
                "Recipe mismatch."
            )

        elseif Result == "NotEnough" then

            SetState(
                "Not enough spirit stones."
            )

        end

    end
)


--============================================================
-- REQUEST CRAFT
--
-- CRAFT PILLS:
--     "craft"
--
-- HIRE ALCHEMIST:
--     "alchemist"
--
-- BOTH SEND THE HERB COUNTS.
--============================================================

local function RequestCraft(
    Recipe
)

    if not MASTER_ENABLED then
        return false
    end

    if not RecipeIsValid(
        Recipe
    )
    then

        SetState(
            "Invalid recipe."
        )

        return false
    end

    local Herbs =
        BuildHerbCountsFromRecipe(
            Recipe
        )

    local Action

    if CRAFT_METHOD
        == "Hire Alchemist"
    then

        Action =
            "alchemist"

    else

        Action =
            "craft"

    end

    LastCraftResult =
        nil

    SetState(
        CRAFT_METHOD
        ..
        " | sending Recipe..."
    )

    local FireSuccess,
        FireError =
        pcall(function()

            Clicked:FireServer(

                "AlchemyController",

                false,

                Action,

                Herbs

            )

        end)

    if not FireSuccess then

        SetState(
            "Remote error: "
            ..
            tostring(
                FireError
            )
        )

        return false
    end


    --========================================================
    -- HIRE ALCHEMIST MAY NOT USE THE SAME RESULT EVENT
    -- AS NORMAL CRAFT.
    --
    -- Therefore the request itself is considered accepted
    -- if the remote fired successfully, while normal craft
    -- still waits for the server craft result.
    --========================================================

    if CRAFT_METHOD
        == "Hire Alchemist"
    then

        SetState(
            "Hire Alchemist request sent."
        )

        task.wait(0.15)

        return true

    end


    local Start =
        os.clock()


    while MASTER_ENABLED
        and not LastCraftResult
    do

        if
            os.clock() -
            Start
            >
            ACTION_TIMEOUT
        then

            break

        end

        task.wait(
            0.05
        )

    end


    return LastCraftResult ==
        "Success"

end


--============================================================
-- WAIT MINIGAME
--============================================================

local function WaitForMinigame()

    local Start =
        os.clock()

    while MASTER_ENABLED do

        if Minigame.Visible then

            SetState(
                "Rhythm minigame..."
            )

            return true

        end

        if
            os.clock() -
            Start
            >
            ACTION_TIMEOUT
        then

            return false

        end

        task.wait(
            0.05
        )

    end

    return false
end


--============================================================
-- WAIT FURNACE
--============================================================

local function WaitForFurnace()

    local Start =
        os.clock()

    while MASTER_ENABLED do

        if WaitFrame.Visible then
            return true
        end

        if
            os.clock() -
            Start
            >
            ACTION_TIMEOUT
        then

            return false

        end

        task.wait(
            0.05
        )

    end

    return false
end


--============================================================
-- WAIT FURNACE TIMER
--============================================================

local function WaitForPillTimer()

    SetState(
        "Waiting for furnace timer..."
    )

    local Start =
        os.clock()

    while MASTER_ENABLED do

        if
            os.clock() -
            Start
            >
            PILL_TIMER_TIMEOUT
        then

            SetState(
                "Furnace exceeded 800 seconds."
            )

            return false

        end

        local TimeObject =
            WaitFrame:FindFirstChild(
                "Time"
            )

        if TimeObject
            and TimeObject:IsA(
                "TextLabel"
            )
        then

            local Text =
                tostring(
                    TimeObject.Text
                )

            local Number =
                tonumber(
                    string.match(
                        Text,
                        "%-?%d+%.?%d*"
                    )
                )

            if Number then

                if Number <= 0 then
                    return true
                end

                SetState(
                    "Furnace: "
                    ..
                    string.format(
                        "%.1f",
                        Number
                    )
                    ..
                    "s"
                )

            end

        end

        local Selection =
            WaitFrame:FindFirstChild(
                "Selection"
            )

        if Selection
            and Selection.Visible
        then

            return true

        end

        task.wait(
            TIMER_POLL
        )

    end

    return false
end


--============================================================
-- WAIT TAKE PILL
--============================================================

--============================================================
-- AUTO TAKE PILL — CLIENTALCHEMY STATE DETECTION
--============================================================
-- IMPORTANT:
-- This version keeps the behavior of the older working Take Pill
-- implementation, but makes it retry safely when ClientAlchemy
-- recreates the Selection button or ignores the first activation.
--
-- We do NOT require WaitFrame itself to disappear.  The reliable
-- client-side transition is the Take Pill Selection button becoming
-- hidden/replaced.  Requiring WaitFrame.Visible == false was causing
-- the newer version to report failure even when the game's handler
-- had accepted the pill.
--============================================================

local TakePillBusy = false
local TakePillLastResult = false
local TakePillCycle = 0

local function GetAlchemyWaitFrame()
    local PlayerGui = LocalPlayer:FindFirstChild("PlayerGui")
    if not PlayerGui then
        return nil
    end

    local ScreenGui = PlayerGui:FindFirstChild("ScreenGui")
    if ScreenGui then
        local Alchemy = ScreenGui:FindFirstChild("Alchemy")
        if Alchemy then
            local Frame = Alchemy:FindFirstChild("WaitFrame")
            if Frame then
                return Frame
            end
        end
    end

    for _, Gui in ipairs(PlayerGui:GetChildren()) do
        if Gui:IsA("ScreenGui") then
            local Alchemy = Gui:FindFirstChild("Alchemy")
            if Alchemy then
                local Frame = Alchemy:FindFirstChild("WaitFrame")
                if Frame then
                    return Frame
                end
            end
        end
    end

    return nil
end

-- Always obtain a LIVE Selection object.
-- ClientAlchemy may destroy/recreate this button between cycles.
local function GetTakePillButton()
    local Frame = GetAlchemyWaitFrame()
    if not Frame then
        return nil
    end

    local Direct = Frame:FindFirstChild("Selection")

    if Direct
        and Direct:IsA("GuiButton")
        and Direct.Visible
    then
        return Direct
    end

    -- Fallback in case Selection is temporarily nested.
    for _, Object in ipairs(Frame:GetDescendants()) do
        if Object.Name == "Selection"
            and Object:IsA("GuiButton")
            and Object.Visible
        then
            return Object
        end
    end

    return nil
end

local function WaitForTakePillVisible(Timeout, Cycle)
    local Start = os.clock()

    SetState("Waiting for ClientAlchemy Take Pill...")

    while MASTER_ENABLED and (not Cycle or Cycle == TakePillCycle) do
        local Selection = GetTakePillButton()

        if Selection then
            return Selection
        end

        if Timeout and os.clock() - Start >= Timeout then
            return nil
        end

        task.wait(0.05)
    end

    return nil
end

-- A Take Pill is accepted when the live Selection button disappears.
-- ClientAlchemy can rebuild WaitFrame/Selection during this transition,
-- so this check always searches PlayerGui again instead of trusting an old
-- Instance reference.
local function WaitForTakePillAccepted(Cycle, Timeout)
    local Start = os.clock()
    local ClearSince = nil

    while MASTER_ENABLED and Cycle == TakePillCycle do
        local Selection = GetTakePillButton()

        if not Selection then
            if ClearSince == nil then
                ClearSince = os.clock()
            elseif os.clock() - ClearSince >= 0.12 then
                return true
            end
        else
            ClearSince = nil
        end

        if os.clock() - Start >= Timeout then
            return false
        end

        task.wait(0.03)
    end

    return false
end

local function TriggerTakePill(Selection)
    if not Selection or not Selection:IsA("GuiButton") then
        return false
    end

    -- ClientAlchemy connects to MouseButton1Click, so use the real signal
    -- when the executor exposes firesignal.
    if typeof(firesignal) == "function" then
        local ok = pcall(function()
            firesignal(Selection.MouseButton1Click)
        end)

        if ok then
            return true
        end
    end

    local ok = pcall(function()
        Selection:Activate()
    end)

    return ok
end

local function FinishPill(RecipeNumber)
    if not AUTO_TAKE_PILL then
        return true
    end

    if TakePillBusy then
        while TakePillBusy and MASTER_ENABLED do
            task.wait(0.05)
        end
        return TakePillLastResult
    end

    TakePillBusy = true
    TakePillLastResult = false
    TakePillCycle += 1

    local Cycle = TakePillCycle

    -- Recovery configuration.
    -- We do not fail just because ClientAlchemy rebuilt its GUI.
    local MAX_TOTAL_WAIT = 30
    local INITIAL_WAIT = 0.30
    local RETRY_DELAY = 0.12
    local VERIFY_TIMEOUT = 1.25
    local RESET_STABLE_TIME = 0.20

    local Started = os.clock()
    local WasRecovery = false
    local Attempt = 0

    RecoveryCycle += 1
    RecoveryAttempts = 0
    RecoveryLastRecipe = RecipeNumber
    SetRecoveryState(
        "WAITING",
        RecipeNumber,
        "SEARCHING",
        "Waiting for Take Pill UI"
    )

    task.wait(INITIAL_WAIT)

    --============================================================
    -- V10 TAKE PILL RECOVERY / RESET CYCLE
    --============================================================
    --
    -- Every cycle is:
    --
    --   WAIT
    --     -> RESCAN PLAYERGUI
    --     -> REACQUIRE LIVE SELECTION
    --     -> TRIGGER
    --     -> VERIFY
    --     -> WAIT FOR RESET
    --     -> CONFIRMED
    --
    -- If ANY stage fails, the script starts over from RESCAN.
    -- No Selection object is reused after a failed attempt.
    --
    -- This is specifically designed for the case where ClientAlchemy
    -- destroys/recreates Selection after several consecutive pills.
    --============================================================

    while MASTER_ENABLED and Cycle == TakePillCycle do
        if os.clock() - Started >= MAX_TOTAL_WAIT then
            -- Start a fresh recovery window rather than permanently
            -- killing the batch because of one GUI rebuild.
            Started = os.clock()
            RecoveryCycle += 1
            WasRecovery = true
            RecoveryState = "RECOVERY"
            RecoveryLastAction = "Recovery window restarted"
            RecoveryLastUI = "FULL RESCAN"
            UpdateRecoveryUI()
        end

        --========================================================
        -- 1. FULL RESCAN / REACQUIRE
        --========================================================
        RecoveryState = WasRecovery and "RECOVERY" or "WAITING"
        RecoveryLastAction = "Rescanning PlayerGui"
        RecoveryLastUI = "SEARCHING"
        UpdateRecoveryUI()

        local Selection = GetTakePillButton()

        if not Selection then
            Selection = WaitForTakePillVisible(1.50, Cycle)
        end

        if not Selection then
            WasRecovery = true
            RecoveryState = "RECOVERY"
            RecoveryLastAction = "Take Pill UI missing -> retrying scan"
            RecoveryLastUI = "REBUILDING"
            UpdateRecoveryUI()
            task.wait(RETRY_DELAY)
            continue
        end

        --========================================================
        -- 2. VALIDATE THE INSTANCE IS STILL LIVE
        --========================================================
        -- The UI may have been rebuilt between the scan and this point.
        -- Confirm the exact object again before firing it.
        local LiveSelection = GetTakePillButton()

        if not LiveSelection then
            WasRecovery = true
            RecoveryState = "RECOVERY"
            RecoveryLastAction = "Selection became stale -> reacquiring"
            RecoveryLastUI = "STALE"
            UpdateRecoveryUI()
            task.wait(RETRY_DELAY)
            continue
        end

        Selection = LiveSelection
        Attempt += 1
        RecoveryAttempts = Attempt
        RecoveryState = WasRecovery and "RECOVERING" or "NORMAL"
        RecoveryLastAction = "Trigger Take Pill"
        RecoveryLastUI = "SELECTION READY"
        UpdateRecoveryUI()

        --========================================================
        -- 3. TRIGGER
        --========================================================
        local Triggered = TriggerTakePill(Selection)

        if not Triggered then
            WasRecovery = true
            RecoveryState = "RECOVERY"
            RecoveryLastAction = "Trigger failed -> reacquiring UI"
            RecoveryLastUI = "TRIGGER FAILED"
            UpdateRecoveryUI()
            task.wait(RETRY_DELAY)
            continue
        end

        --========================================================
        -- 4. VERIFY ACCEPTANCE
        --========================================================
        RecoveryLastAction = "Verifying Take Pill transition"
        RecoveryLastUI = "VERIFYING"
        UpdateRecoveryUI()

        task.wait(0.06)

        if not WaitForTakePillAccepted(Cycle, VERIFY_TIMEOUT) then
            -- The button may have been recreated while we were verifying.
            -- Never click the old object again. Start from a new scan.
            WasRecovery = true
            RecoveryState = "RECOVERY"
            RecoveryLastAction = "Verification failed -> full UI rescan"
            RecoveryLastUI = "REBUILDING"
            UpdateRecoveryUI()
            task.wait(RETRY_DELAY)
            continue
        end

        --========================================================
        -- 5. RESET CONFIRMATION
        --========================================================
        -- Give ClientAlchemy a short stable period. This prevents a
        -- transient Selection rebuild from being mistaken for success.
        RecoveryLastAction = "Waiting for ClientAlchemy reset"
        RecoveryLastUI = "RESETTING"
        UpdateRecoveryUI()

        local ResetSince = os.clock()

        while MASTER_ENABLED and Cycle == TakePillCycle do
            local CurrentSelection = GetTakePillButton()

            if not CurrentSelection then
                if os.clock() - ResetSince >= RESET_STABLE_TIME then
                    break
                end
            else
                -- ClientAlchemy recreated the Selection instead of fully
                -- resetting. Do NOT release the batch; return to RESCAN.
                WasRecovery = true
                RecoveryState = "RECOVERY"
                RecoveryLastAction = "Selection rebuilt during reset"
                RecoveryLastUI = "RESCAN REQUIRED"
                UpdateRecoveryUI()
                Selection = nil
                break
            end

            task.wait(0.04)
        end

        if Selection == nil then
            task.wait(RETRY_DELAY)
            continue
        end

        --========================================================
        -- 6. SUCCESS
        --========================================================
        LastPillTakenTime = os.clock()
        TakePillLastResult = true
        TakePillBusy = false

        RecoveryState = WasRecovery and "RECOVERED" or "SUCCESS"
        RecoveryLastUI = "ACCEPTED"
        RecoveryLastAction = "Take Pill confirmed"
        UpdateRecoveryUI()

        ReportTakePillSuccess(RecipeNumber, WasRecovery)

        SetState(
            "Recipe " .. tostring(RecipeNumber)
            .. " | Take Pill confirmed."
        )

        return true
    end

    TakePillBusy = false
    TakePillLastResult = false
    RecoveryState = "STOPPED"
    RecoveryLastAction = "Take Pill cycle stopped"
    RecoveryLastUI = "STOPPED"
    UpdateRecoveryUI()
    SetState("Take Pill recovery stopped.")
    return false
end

-- PERFECT RHYTHM
--============================================================

if not Rhythm.__AlchemyAutomationUltimatePatched then

    Rhythm.__AlchemyAutomationUltimatePatched =
        true

    local OriginalSpawnCircle =
        Rhythm.SpawnCircle

    Rhythm.SpawnCircle =
        function(
            Container,
            Position,
            Callback
        )

            if not MASTER_ENABLED
                or not AUTO_PERFECT
            then

                return OriginalSpawnCircle(
                    Container,
                    Position,
                    Callback
                )

            end

            local Button =
                Instance.new(
                    "TextButton"
                )

            Button.Size =
                UDim2.new(
                    0,
                    90,
                    0,
                    90
                )

            Button.Position =
                Position

            Button.AnchorPoint =
                Vector2.new(
                    0.5,
                    0.5
                )

            Button.BackgroundColor3 =
                Color3.new(
                    1,
                    1,
                    1
                )

            Button.BackgroundTransparency =
                1

            Button.Text =
                ""

            Button.AutoButtonColor =
                false

            Button.ZIndex =
                10

            Button.Parent =
                Container

            local Corner =
                Instance.new(
                    "UICorner"
                )

            Corner.CornerRadius =
                UDim.new(
                    1,
                    0
                )

            Corner.Parent =
                Button

            local Stroke =
                Instance.new(
                    "UIStroke"
                )

            Stroke.Color =
                Color3.new(
                    1,
                    1,
                    1
                )

            Stroke.Thickness =
                3

            Stroke.Transparency =
                0

            Stroke.Parent =
                Button

            local Ring =
                Instance.new(
                    "Frame"
                )

            Ring.Size =
                UDim2.new(
                    0,
                    360,
                    0,
                    360
                )

            Ring.Position =
                Position

            Ring.AnchorPoint =
                Vector2.new(
                    0.5,
                    0.5
                )

            Ring.BackgroundTransparency =
                1

            Ring.ZIndex =
                5

            Ring.Parent =
                Container

            local RingCorner =
                Instance.new(
                    "UICorner"
                )

            RingCorner.CornerRadius =
                UDim.new(
                    1,
                    0
                )

            RingCorner.Parent =
                Ring

            local RingStroke =
                Instance.new(
                    "UIStroke"
                )

            RingStroke.Color =
                Color3.new(
                    1,
                    1,
                    1
                )

            RingStroke.Thickness =
                6

            RingStroke.Transparency =
                0

            RingStroke.Parent =
                Ring

            TweenService:Create(

                Button,

                TweenInfo.new(
                    0.3
                ),

                {
                    BackgroundTransparency = 0.5
                }

            ):Play()

            local ShrinkTween =
                TweenService:Create(

                    Ring,

                    TweenInfo.new(
                        1.2,
                        Enum.EasingStyle.Linear
                    ),

                    {
                        Size =
                            UDim2.new(
                                0,
                                0,
                                0,
                                0
                            )
                    }

                )

            ShrinkTween:Play()

            local Finished =
                false

            local function Complete()

                if Finished then
                    return
                end

                Finished =
                    true

                ShrinkTween:Cancel()

                Stroke.Color =
                    Color3.fromRGB(
                        0,
                        255,
                        255
                    )

                TweenService:Create(

                    Button,

                    TweenInfo.new(
                        0.2
                    ),

                    {
                        Size =
                            UDim2.new(
                                0,
                                108,
                                0,
                                108
                            ),

                        BackgroundTransparency =
                            1
                    }

                ):Play()

                Debris:AddItem(
                    Button,
                    0.25
                )

                Debris:AddItem(
                    Ring,
                    0.25
                )

                if Callback then

                    Callback(
                        "PERFECT",
                        300
                    )

                end

            end

            local TargetTime =
                os.clock()
                +
                TARGET_DELAY

            task.spawn(function()

                while
                    not Finished
                    and MASTER_ENABLED
                    and AUTO_PERFECT
                do

                    local Remaining =
                        TargetTime -
                        os.clock()

                    if Remaining <= 0 then
                        break
                    end

                    if Remaining > 0.05 then

                        task.wait(
                            Remaining -
                            0.02
                        )

                    else

                        task.wait()

                    end

                end

                if Finished then
                    return
                end

                local Difference =
                    math.abs(
                        TargetTime -
                        os.clock()
                    )

                if Difference <=
                    PERFECT_WINDOW
                then

                    Complete()

                end

            end)

            task.delay(
                1.25,
                function()

                    if Finished then
                        return
                    end

                    Finished =
                        true

                    Debris:AddItem(
                        Button,
                        0.25
                    )

                    Debris:AddItem(
                        Ring,
                        0.25
                    )

                    if Callback then

                        Callback(
                            "TERRIBLE",
                            0
                        )

                    end

                end
            )

        end

end


--============================================================
-- CRAFT ONE RECIPE
--============================================================

local function CraftRecipe(
    RecipeNumber
)

    if CraftRunning then
        return false
    end

    if not MASTER_ENABLED then
        return false
    end

    RecipeNumber =
        tonumber(RecipeNumber)

    if not RecipeNumber then
        return false
    end

    RecipeNumber =
        math.floor(
            RecipeNumber
        )

    local Recipe =
        Recipes[RecipeNumber]

    --========================================================
    -- IMPORTANT:
    -- Missing recipe FAILS instead of being skipped.
    --========================================================

    if not Recipe then

        AddHistory(
            RecipeNumber,
            false,
            "Recipe does not exist."
        )

        SetState(
            "Recipe "
            ..
            tostring(RecipeNumber)
            ..
            " is missing."
        )

        return false
    end

    if not RecipeIsValid(
        Recipe
    )
    then

        AddHistory(
            RecipeNumber,
            false,
            "Recipe is incomplete."
        )

        SetState(
            "Recipe "
            ..
            tostring(RecipeNumber)
            ..
            " is incomplete."
        )

        return false
    end

    CraftRunning =
        true

    CurrentRecipeNumber =
        RecipeNumber

    BatchCurrent =
        RecipeNumber

    UpdateRuntimeStatus()

    local Success =
        false

    local ErrorMessage

    local ExecutionSuccess,
        ExecutionError =
        pcall(function()

            SetState(
                "Recipe "
                ..
                tostring(
                    RecipeNumber
                )
                ..
                " | "
                ..
                CRAFT_METHOD
            )

            if not RequestCraft(
                Recipe
            )
            then

                ErrorMessage =
                    "Craft request failed."

                return
            end

            --================================================
            -- HIRE ALCHEMIST
            --
            -- The alchemist request is already the completed
            -- server-side crafting method, so do not force the
            -- normal rhythm/furnace flow onto it.
            --================================================

            if CRAFT_METHOD
                == "Hire Alchemist"
            then

                Success =
                    true

                return

            end

            --================================================
            -- NORMAL CRAFT PILLS FLOW
            --================================================

            if not WaitForMinigame() then

                ErrorMessage =
                    "Minigame timeout."

                return
            end

            local MinigameStart =
                os.clock()

            while MASTER_ENABLED
                and Minigame.Visible
            do

                if
                    os.clock() -
                    MinigameStart
                    >
                    ACTION_TIMEOUT
                then

                    ErrorMessage =
                        "Minigame completion timeout."

                    return
                end

                task.wait(
                    0.05
                )

            end

            if not WaitForFurnace() then

                ErrorMessage =
                    "Furnace state timeout."

                return
            end

            if not WaitForPillTimer() then

                ErrorMessage =
                    "Furnace timer timeout."

                return
            end

            if not FinishPill(RecipeNumber) then

                ErrorMessage =
                    "Take Pill failed."

                return
            end

            Success =
                true

        end)


    if not ExecutionSuccess then

        ErrorMessage =
            tostring(
                ExecutionError
            )

    end

    CraftRunning =
        false

    if Success then

        AddHistory(
            RecipeNumber,
            true,
            CRAFT_METHOD
            ..
            " | Success"
        )

        SetState(
            "Recipe "
            ..
            tostring(
                RecipeNumber
            )
            ..
            " complete."
        )

    else

        AddHistory(
            RecipeNumber,
            false,
            ErrorMessage
            or
            "Unknown failure."
        )

        SetState(
            "Recipe "
            ..
            tostring(
                RecipeNumber
            )
            ..
            " FAILED."
        )

    end

    UpdateRuntimeStatus()

    return Success
end


--============================================================
-- BATCH ENGINE
--============================================================

local function StopBatch(
    Reason
)

    BATCH_RUNNING =
        false

    BatchCurrent =
        nil

    SetState(
        Reason
        or
        "Batch stopped."
    )

    UpdateRuntimeStatus()

end


--============================================================
-- START BATCH
--
-- STRICT:
-- 36 -> 37 -> 38 -> 39 -> ...
--
-- If 38 is missing:
-- 36 -> 37 -> STOP
--
-- It NEVER silently jumps to 39.
--============================================================

local function StartBatch(
    StartNumber,
    EndNumber
)

    StartNumber =
        tonumber(
            StartNumber
        )

    EndNumber =
        tonumber(
            EndNumber
        )

    if not StartNumber
        or not EndNumber
    then

        WindUI:Notify({

            Title =
                "Batch Craft",

            Content =
                "Enter both Start and End recipe numbers.",

            Duration =
                3

        })

        return
    end

    StartNumber =
        math.floor(
            StartNumber
        )

    EndNumber =
        math.floor(
            EndNumber
        )

    if StartNumber < 1
        or EndNumber < 1
    then

        WindUI:Notify({

            Title =
                "Batch Craft",

            Content =
                "Recipe numbers must be 1 or higher.",

            Duration =
                3

        })

        return
    end

    if StartNumber >
        EndNumber
    then

        WindUI:Notify({

            Title =
                "Batch Craft",

            Content =
                "Start must be <= End.",

            Duration =
                3

        })

        return
    end

    if EndNumber >
        MAX_RECIPES
    then

        WindUI:Notify({

            Title =
                "Batch Craft",

            Content =
                "Maximum recipe number is "
                ..
                tostring(
                    MAX_RECIPES
                )
                ..
                ".",

            Duration =
                3

        })

        return
    end

    if BATCH_RUNNING then

        WindUI:Notify({

            Title =
                "Batch Craft",

            Content =
                "A batch is already running.",

            Duration =
                3

        })

        return
    end

    --========================================================
    -- STRICT PRE-CHECK
    --
    -- Verify EVERY recipe exists and is valid BEFORE starting.
    --
    -- This prevents:
    -- 36 -> 37 -> 39
    --
    -- if 38 doesn't exist.
    --========================================================

    for Number = StartNumber, EndNumber do

        local Recipe =
            Recipes[Number]

        if not Recipe then

            WindUI:Notify({

                Title =
                    "Batch Blocked",

                Content =
                    "Recipe "
                    ..
                    tostring(Number)
                    ..
                    " is missing.\n"
                    ..
                    "Batch will not skip it.",

                Duration =
                    5

            })

            SetState(
                "Batch blocked: missing Recipe "
                ..
                tostring(Number)
            )

            return
        end

        if not RecipeIsValid(
            Recipe
        )
        then

            WindUI:Notify({

                Title =
                    "Batch Blocked",

                Content =
                    "Recipe "
                    ..
                    tostring(Number)
                    ..
                    " is incomplete.",

                Duration =
                    5

            })

            SetState(
                "Batch blocked: invalid Recipe "
                ..
                tostring(Number)
            )

            return
        end

    end

    BatchStart =
        StartNumber

    BatchEnd =
        EndNumber

    BatchCurrent =
        StartNumber

    -- New batch report counters. Lifetime per-recipe totals remain available.
    TakePillSuccessBatch = 0

    BATCH_RUNNING =
        true

    UpdateRuntimeStatus()

    WindUI:Notify({

        Title =
            "Batch Started",

        Content =
            tostring(
                StartNumber
            )
            ..
            " -> "
            ..
            tostring(
                EndNumber
            )
            ..
            "\nMethod: "
            ..
            CRAFT_METHOD,

        Duration =
            4

    })


    task.spawn(function()

        local Current =
            StartNumber

        while
            MASTER_ENABLED
            and
            BATCH_RUNNING
        do

            BatchCurrent =
                Current

            UpdateRuntimeStatus()

            --================================================
            -- ABSOLUTE SEQUENTIAL CHECK
            --================================================

            if Current < StartNumber
                or Current > EndNumber
            then

                StopBatch(
                    "Batch sequence boundary reached."
                )

                return

            end

            --================================================
            -- RECHECK RECIPE
            --================================================

            local Recipe =
                Recipes[Current]

            if not Recipe then

                AddHistory(
                    Current,
                    false,
                    "Recipe disappeared during batch. STOPPED."
                )

                StopBatch(
                    "Batch stopped: Recipe "
                    ..
                    tostring(Current)
                    ..
                    " is missing."
                )

                return
            end

            if not RecipeIsValid(
                Recipe
            )
            then

                AddHistory(
                    Current,
                    false,
                    "Recipe became invalid during batch. STOPPED."
                )

                StopBatch(
                    "Batch stopped: Recipe "
                    ..
                    tostring(Current)
                    ..
                    " is invalid."
                )

                return
            end

            --================================================
            -- CRAFT EXACT CURRENT RECIPE
            --================================================

            local Success =
                CraftRecipe(
                    Current
                )

            if not Success then

                StopBatch(
                    "Batch stopped at Recipe "
                    ..
                    tostring(Current)
                    ..
                    "."
                )

                return
            end

            --================================================
            -- NORMAL COMPLETION
            --================================================

            if not BATCH_REPEAT
                and
                Current >= EndNumber
            then

                local FinishedStart =
                    StartNumber

                local FinishedEnd =
                    EndNumber

                print("[Alchemy V9] ============================================")
                print("[Alchemy V9] [Take Pill Report] BATCH COMPLETE")
                print("[Alchemy V9] Range: " .. tostring(FinishedStart) .. " -> " .. tostring(FinishedEnd))
                print("[Alchemy V9] Successful Take Pills this batch: " .. tostring(TakePillSuccessBatch))
                print("[Alchemy V9] Successful Take Pills lifetime: " .. tostring(TakePillSuccessTotal))
                print("[Alchemy V9] Per-recipe totals:")
                for ReportRecipe = FinishedStart, FinishedEnd do
                    print("[Alchemy V9]   Recipe " .. tostring(ReportRecipe) .. " = " .. tostring(TakePillSuccessByRecipe[ReportRecipe] or 0))
                end
                print("[Alchemy V9] ============================================")

                StopBatch(
                    "Batch complete: "
                    ..
                    tostring(
                        FinishedStart
                    )
                    ..
                    " -> "
                    ..
                    tostring(
                        FinishedEnd
                    )
                )

                WindUI:Notify({

                    Title =
                        "Batch Complete",

                    Content =
                        "Recipes "
                        ..
                        tostring(
                            FinishedStart
                        )
                        ..
                        " -> "
                        ..
                        tostring(
                            FinishedEnd
                        )
                        ..
                        " completed.",

                    Duration =
                        4

                })

                return
            end

            --================================================
            -- NEXT RECIPE
            --
            -- EXACTLY +1
            --================================================

            Current += 1

            if BATCH_REPEAT
                and
                Current > EndNumber
            then

                Current =
                    StartNumber

            end

            BatchCurrent =
                Current

            UpdateRuntimeStatus()

            --================================================
            -- EXACT 2 SECOND DELAY AFTER FURNACE-OUT ANIMATION
            --================================================

            if LastPillTakenTime then

                local Elapsed =
                    os.clock()
                    -
                    LastPillTakenTime

                local Remaining =
                    PILL_WAIT_TIME
                    -
                    Elapsed

                while
                    MASTER_ENABLED
                    and
                    BATCH_RUNNING
                    and
                    Remaining > 0
                do

                    SetState(
                        "Next Recipe "
                        ..
                        tostring(
                            Current
                        )
                        ..
                        " in "
                        ..
                        string.format(
                            "%.1f",
                            Remaining
                        )
                        ..
                        "s"
                    )

                    task.wait(
                        math.min(
                            0.1,
                            Remaining
                        )
                    )

                    Elapsed =
                        os.clock()
                        -
                        LastPillTakenTime

                    Remaining =
                        PILL_WAIT_TIME
                        -
                        Elapsed

                end

                LastPillTakenTime =
                    nil

            end

        end

        if BATCH_RUNNING then

            StopBatch(
                "Batch stopped."
            )

        end

    end)

end


--============================================================
-- AUTOMATION CONTROLS
--============================================================

AutomationTab:Toggle({

    Title =
        "Master Switch",

    Value =
        false,

    Callback =
        function(Value)

            MASTER_ENABLED =
                Value

            if not Value then

                BATCH_RUNNING =
                    false

                BatchCurrent =
                    nil

                CraftRunning =
                    false

                SetState(
                    "Disabled"
                )

            else

                SetState(
                    "Ready"
                )

            end

            UpdateRuntimeStatus()

        end

})


AutomationTab:Toggle({

    Title =
        "Auto Craft",

    Value =
        false,

    Callback =
        function(Value)

            AUTO_CRAFT =
                Value

            if Value then

                SetState(
                    "Auto Craft enabled."
                )

            else

                SetState(
                    "Auto Craft disabled."
                )

            end

        end

})


AutomationTab:Toggle({

    Title =
        "Auto Perfect Rhythm",

    Value =
        true,

    Callback =
        function(Value)

            AUTO_PERFECT =
                Value

        end

})


AutomationTab:Toggle({

    Title =
        "Auto Take Pill",

    Value =
        true,

    Callback =
        function(Value)

            AUTO_TAKE_PILL =
                Value

        end

})


AutomationTab:Button({

    Title =
        "Stop All Automation",

    Icon =
        "stop-circle",

    Callback =
        function()

            BATCH_RUNNING =
                false

            AUTO_CRAFT =
                false

            CraftRunning =
                false

            LastPillTakenTime =
                nil

            SetState(
                "All automation stopped."
            )

            UpdateRuntimeStatus()

        end

})


--============================================================
-- BATCH UI
--============================================================

local BatchSection =
    BatchTab:Section({

        Title =
            "Batch Range"

    })


local BatchStartValue = nil
local BatchEndValue = nil


local BatchStartInput =
    BatchSection:Input({

        Title =
            "Start Recipe",

        Desc =
            "Example: 36",

        Placeholder =
            "Enter start recipe",

        Callback =
            function(Value)

                local Number =
                    tonumber(
                        tostring(
                            Value
                            or
                            ""
                        )
                    )

                if Number then

                    BatchStartValue =
                        math.floor(Number)

                else

                    BatchStartValue =
                        nil

                end

            end

    })


local BatchEndInput =
    BatchSection:Input({

        Title =
            "End Recipe",

        Desc =
            "Example: 89",

        Placeholder =
            "Enter end recipe",

        Callback =
            function(Value)

                local Number =
                    tonumber(
                        tostring(
                            Value
                            or
                            ""
                        )
                    )

                if Number then

                    BatchEndValue =
                        math.floor(Number)

                else

                    BatchEndValue =
                        nil

                end

            end

    })


--============================================================
-- REPEAT
--============================================================

BatchSection:Toggle({

    Title =
        "Repeat Batch",

    Value =
        false,

    Callback =
        function(Value)

            BATCH_REPEAT =
                Value

        end

})


--============================================================
-- START BATCH
--============================================================

BatchSection:Button({

    Title =
        "Start Batch",

    Icon =
        "play",

    Callback =
        function()

            if not MASTER_ENABLED then

                WindUI:Notify({

                    Title =
                        "Batch Craft",

                    Content =
                        "Enable Master Switch first.",

                    Duration =
                        3

                })

                return
            end

            if not BatchStartValue
                or not BatchEndValue
            then

                WindUI:Notify({

                    Title =
                        "Batch Craft",

                    Content =
                        "Enter both Start and End recipe numbers.",

                    Duration =
                        3

                })

                return
            end

            StartBatch(
                BatchStartValue,
                BatchEndValue
            )

        end

})


--============================================================
-- STOP BATCH
--============================================================

BatchSection:Button({

    Title =
        "Stop Batch",

    Icon =
        "square",

    Callback =
        function()

            StopBatch(
                "Batch manually stopped."
            )

        end

})


--============================================================
-- BATCH INFORMATION
--============================================================

BatchSection:Paragraph({

    Title =
        "Strict Sequential Processing",

    Text =
        "Example:\n"
        ..
        "36 -> 37 -> 38 -> 39 -> ... -> 89\n\n"
        ..
        "Every recipe must exist and contain 6 herbs.\n"
        ..
        "Missing or failed recipes STOP the batch.\n"
        ..
        "The system never silently skips a recipe."

})


--============================================================
-- QUICK RANGES
--============================================================

local QuickSection =
    BatchTab:Section({

        Title =
            "Quick Ranges"

    })


QuickSection:Button({

    Title =
        "Recipes 1 -> 27",

    Callback =
        function()

            BatchStartValue =
                1

            BatchEndValue =
                27

            StartBatch(
                1,
                27
            )

        end

})


QuickSection:Button({

    Title =
        "Recipes 54 -> 67",

    Callback =
        function()

            BatchStartValue =
                54

            BatchEndValue =
                67

            StartBatch(
                54,
                67
            )

        end

})


QuickSection:Button({

    Title =
        "Recipes 36 -> 89",

    Callback =
        function()

            BatchStartValue =
                36

            BatchEndValue =
                89

            StartBatch(
                36,
                89
            )

        end

})


--============================================================
-- SINGLE RECIPE
--============================================================

local SingleSection =
    BatchTab:Section({

        Title =
            "Single Recipe"

    })


local SingleRecipeValue = nil


local SingleRecipeInput =
    SingleSection:Input({

        Title =
            "Recipe Number",

        Desc =
            "Craft one saved recipe.",

        Placeholder =
            "Example: 36",

        Callback =
            function(Value)

                local Number =
                    tonumber(
                        tostring(
                            Value
                            or
                            ""
                        )
                    )

                if Number then

                    SingleRecipeValue =
                        math.floor(Number)

                else

                    SingleRecipeValue =
                        nil

                end

            end

    })


SingleSection:Button({

    Title =
        "Craft This Recipe Once",

    Icon =
        "flask-conical",

    Callback =
        function()

            if not MASTER_ENABLED then

                WindUI:Notify({

                    Title =
                        "Alchemy",

                    Content =
                        "Enable Master Switch first.",

                    Duration =
                        3

                })

                return
            end

            if BATCH_RUNNING then

                WindUI:Notify({

                    Title =
                        "Alchemy",

                    Content =
                        "Stop the current batch first.",

                    Duration =
                        3

                })

                return
            end

            if not SingleRecipeValue then

                WindUI:Notify({

                    Title =
                        "Alchemy",

                    Content =
                        "Enter a Recipe Number first.",

                    Duration =
                        3

                })

                return
            end

            task.spawn(function()

                CraftRecipe(
                    SingleRecipeValue
                )

            end)

        end

})


--============================================================
-- HISTORY
--============================================================

local HistorySection =
    HistoryTab:Section({

        Title =
            "Craft History"

    })


local HistoryParagraph =
    HistorySection:Paragraph({

        Title =
            "Recent Crafts",

        Text =
            "No history yet."

    })


local function FormatHistory()

    if #CraftHistory == 0 then
        return "No history yet."
    end

    local Lines = {}

    local Limit =
        math.min(
            #CraftHistory,
            30
        )

    for Index = 1, Limit do

        local Entry =
            CraftHistory[Index]

        local Result =
            Entry.Success
            and
            "SUCCESS"
            or
            "FAILED"

        table.insert(
            Lines,

            "#"
            ..
            tostring(
                Entry.Recipe
            )
            ..
            " | "
            ..
            Result
            ..
            " | "
            ..
            tostring(
                Entry.Method
                or
                "Unknown"
            )
            ..
            "\n"
            ..
            tostring(
                Entry.Timestamp
                or
                "Unknown"
            )
            ..
            "\n"
            ..
            tostring(
                Entry.Reason
                or
                ""
            )

        )

    end

    return table.concat(
        Lines,
        "\n\n"
    )
end


local function RefreshHistoryUI()

    pcall(function()

        HistoryParagraph:Set({

            Title =
                "Recent Crafts",

            Text =
                FormatHistory()

        })

    end)

end


HistorySection:Button({

    Title =
        "Refresh History",

    Icon =
        "refresh-cw",

    Callback =
        function()

            RefreshHistoryUI()

            UpdateRuntimeStatus()

        end

})


HistorySection:Button({

    Title =
        "Clear History",

    Icon =
        "trash",

    Callback =
        function()

            CraftHistory =
                {}

            LastCraftedRecipe =
                nil

            SaveHistory()

            RefreshHistoryUI()

            UpdateRuntimeStatus()

            WindUI:Notify({

                Title =
                    "History",

                Content =
                    "Craft history cleared.",

                Duration =
                    2

            })

        end

})


--============================================================
-- IMPORT / EXPORT
--============================================================

local ImportSection =
    ImportTab:Section({

        Title =
            "Recipe Backup"

    })


local ExportText = ""
local ImportText = ""


local ExportParagraph =
    ImportSection:Paragraph({

        Title =
            "Export",

        Text =
            "Press Export Recipes to create a JSON backup."

    })


ImportSection:Button({

    Title =
        "Export Recipes",

    Icon =
        "upload",

    Callback =
        function()

            local Payload = {

                Version =
                    3,

                ExportedAt =
                    os.time(),

                Recipes =
                    Recipes

            }

            ExportText =
                EncodeJSON(
                    Payload
                )
                or
                ""

            if type(
                setclipboard
            ) == "function"
            then

                pcall(function()

                    setclipboard(
                        ExportText
                    )

                end)

            end

            pcall(function()

                ExportParagraph:Set({

                    Title =
                        "Export Complete",

                    Text =
                        "Recipes exported: "
                        ..
                        tostring(
                            CountRecipes()
                        )
                        ..
                        "\n\nJSON copied to clipboard when supported."

                })

            end)

            SaveText(
                DATA_FOLDER
                ..
                "/recipes_export.json",
                ExportText
            )

            WindUI:Notify({

                Title =
                    "Export Complete",

                Content =
                    tostring(
                        CountRecipes()
                    )
                    ..
                    " recipes exported.",

                Duration =
                    3

            })

        end

})


--============================================================
-- IMPORT
--============================================================

local ImportInput =
    ImportSection:Input({

        Title =
            "Import JSON",

        Desc =
            "Paste exported recipe JSON.",

        Placeholder =
            "Paste JSON...",

        Callback =
            function(Value)

                ImportText =
                    tostring(
                        Value
                        or
                        ""
                    )

            end

    })


ImportSection:Button({

    Title =
        "Import Recipes",

    Icon =
        "download",

    Callback =
        function()

            local Text =
                ImportText

            if
                (
                    not Text
                    or
                    Text == ""
                )
                and
                type(
                    getclipboard
                )
                ==
                "function"
            then

                pcall(function()

                    Text =
                        getclipboard()

                end)

            end

            if not Text
                or
                Text == ""
            then

                WindUI:Notify({

                    Title =
                        "Import",

                    Content =
                        "No JSON data found.",

                    Duration =
                        3

                })

                return
            end

            local Data =
                DecodeJSON(
                    Text
                )

            if type(Data)
                ~= "table"
            then

                WindUI:Notify({

                    Title =
                        "Import",

                    Content =
                        "Invalid JSON.",

                    Duration =
                        3

                })

                return
            end

            local Imported =
                Data.Recipes
                or
                Data

            if type(Imported)
                ~= "table"
            then

                WindUI:Notify({

                    Title =
                        "Import",

                    Content =
                        "No Recipes table found.",

                    Duration =
                        3

                })

                return
            end

            local Added =
                0

            for Key, Recipe in pairs(
                Imported
            ) do

                local Number =
                    tonumber(Key)

                if Number then

                    Number =
                        math.floor(
                            Number
                        )

                    local Normalized =
                        NormalizeRecipe(
                            Recipe
                        )

                    if Number >= 1
                        and
                        Number <=
                        MAX_RECIPES
                        and
                        RecipeIsValid(
                            Normalized
                        )
                    then

                        Recipes[Number] =
                            Normalized

                        Added += 1

                    end

                end

            end

            RefreshRecipeNames()

            SaveRecipes()

            UpdateRuntimeStatus()

            RefreshHistoryUI()

            WindUI:Notify({

                Title =
                    "Import Complete",

                Content =
                    tostring(
                        Added
                    )
                    ..
                    " recipes imported.",

                Duration =
                    4

            })

            SetState(
                "Imported "
                ..
                tostring(
                    Added
                )
                ..
                " recipes."
            )

        end

})


--============================================================
-- COPY JSON
--============================================================

ImportSection:Button({

    Title =
        "Copy Recipe JSON",

    Icon =
        "clipboard",

    Callback =
        function()

            local Payload = {

                Version =
                    3,

                Recipes =
                    Recipes

            }

            local JSON =
                EncodeJSON(
                    Payload
                )

            if type(
                setclipboard
            ) == "function"
            then

                pcall(function()

                    setclipboard(
                        JSON
                    )

                end)

                WindUI:Notify({

                    Title =
                        "Clipboard",

                    Content =
                        "Recipe JSON copied.",

                    Duration =
                        2

                })

            else

                WindUI:Notify({

                    Title =
                        "Clipboard",

                    Content =
                        "Executor does not expose setclipboard.",

                    Duration =
                        3

                })

            end

        end

})


--============================================================
-- STORAGE
--============================================================

local PersistenceSection =
    ImportTab:Section({

        Title =
            "Storage"

    })


PersistenceSection:Paragraph({

    Title =
        "Storage Status",

    Text =
        FS.Available
        and
        (
            "Executor filesystem: AVAILABLE\n"
            ..
            "Recipes: "
            ..
            RECIPE_FILE
            ..
            "\nHistory: "
            ..
            HISTORY_FILE
        )
        or
        (
            "Executor filesystem: NOT AVAILABLE\n"
            ..
            "Recipes remain in memory for this session."
        )

})


PersistenceSection:Button({

    Title =
        "Save Everything Now",

    Icon =
        "save",

    Callback =
        function()

            local RecipesSaved =
                SaveRecipes()

            local HistorySaved =
                SaveHistory()

            WindUI:Notify({

                Title =
                    "Storage",

                Content =
                    "Recipes: "
                    ..
                    tostring(
                        RecipesSaved
                    )
                    ..
                    "\nHistory: "
                    ..
                    tostring(
                        HistorySaved
                    ),

                Duration =
                    3

            })

        end

})


--============================================================
-- AUTO CRAFT LOOP
--============================================================

task.spawn(function()

    while true do

        if not MASTER_ENABLED
            or
            not AUTO_CRAFT
            or
            BATCH_RUNNING
        then

            task.wait(
                0.25
            )

            continue

        end

        if CraftRunning then

            task.wait(
                0.1
            )

            continue

        end

        if CurrentRecipeNumber then

            local Success =
                CraftRecipe(
                    CurrentRecipeNumber
                )

            if not Success then

                AUTO_CRAFT =
                    false

                break

            end

            -- Do not immediately hammer the same recipe.
            if LastPillTakenTime then

                local Elapsed =
                    os.clock()
                    -
                    LastPillTakenTime

                local Remaining =
                    PILL_WAIT_TIME
                    -
                    Elapsed

                while
                    MASTER_ENABLED
                    and
                    AUTO_CRAFT
                    and
                    Remaining > 0
                do

                    SetState(
                        "Auto Craft cooldown: "
                        ..
                        string.format(
                            "%.1f",
                            Remaining
                        )
                        ..
                        "s"
                    )

                    task.wait(
                        math.min(
                            0.1,
                            Remaining
                        )
                    )

                    Elapsed =
                        os.clock()
                        -
                        LastPillTakenTime

                    Remaining =
                        PILL_WAIT_TIME
                        -
                        Elapsed

                end

                LastPillTakenTime =
                    nil

            end

        else

            SetState(
                "Auto Craft waiting for a selected recipe."
            )

            task.wait(
                0.5
            )

        end

    end

end)


--============================================================
-- STARTUP
--============================================================

RefreshRecipeNames()

RefreshHistoryUI()

UpdateRuntimeStatus()

SetState(
    "Ready"
)


WindUI:Notify({

    Title =
        "Alchemy Automation Ultimate",

    Content =
        "Loaded "
        ..
        tostring(
            CountRecipes()
        )
        ..
        " saved recipes.",

    Duration =
        5

})


print(
    "============================================================"
)

print(
    "[Alchemy V9] Loaded."
)
print(
    "[Alchemy V9] Recovery UI cycle: ENABLED"
)
print(
    "[Alchemy V9] Take Pill recipe success reporting: ENABLED"
)

print(
    "[Alchemy Ultimate] Saved recipes:",
    CountRecipes()
)

print(
    "[Alchemy Ultimate] Max recipe ID:",
    MAX_RECIPES
)

print(
    "[Alchemy Ultimate] Furnace timeout:",
    PILL_TIMER_TIMEOUT,
    "seconds"
)

print(
    "[Alchemy Ultimate] Pill cooldown:",
    PILL_WAIT_TIME,
    "seconds"
)

print(
    "[Alchemy Ultimate] Craft method:",
    CRAFT_METHOD
)

print(
    "[Alchemy Ultimate] Filesystem:",
    FS.Available
)

print(
    "============================================================"
)