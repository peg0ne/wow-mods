-- Polisen: paying bounties (0.7). While the mailbox is open and you owe
-- somebody for a fulfilled bounty, a small box under the mail window says
-- who and how much; its button fills in the letter (recipient, subject and
-- gold) and you press Send yourself. When the game says the mail went, the
-- share is marked as paid. Gold you mail by hand counts too when the
-- recipient and the amount are right.
--
-- What is paid is kept on this computer only: b.paid[name] = time.

local _, ns = ...

local COPPER = 10000
local box                  -- the box under the mail window
local filled               -- the debt the letter was last filled in for
local sending              -- the debt in the mail being sent now

-- What this account owes: { { bounty, name, gold, done }, ... }, oldest
-- first. Your own kills cost nothing.
function ns.Debts()
	local list = {}
	for _, b in pairs(ns.db.bounties) do
		local _, done = ns.BountyProgress(b)
		if done and ns.BountyIsMine(b) then
			for _, share in ipairs(ns.BountyShares(b)) do
				if share.gold > 0 and not ns.IsMe(share.name) and share.name ~= b.by and not (b.paid and b.paid[share.name]) then
					table.insert(list, { bounty = b, name = share.name, gold = share.gold, done = done })
				end
			end
		end
	end
	table.sort(list, function(x, y)
		if x.done ~= y.done then return x.done < y.done end
		if x.bounty.id ~= y.bounty.id then return x.bounty.id < y.bounty.id end
		return x.name < y.name
	end)
	return list
end

-- Whether anything is still owed for one bounty.
function ns.BountyOwed(b)
	for _, debt in ipairs(ns.Debts()) do
		if debt.bounty == b then return true end
	end
	return false
end

local function MailOpen()
	return MailFrame and MailFrame:IsShown()
end

local function Refresh()
	if not box then return end
	local debts = ns.Debts()
	local first = debts[1]
	if not first or not MailOpen() then box:Hide() return end
	box.debt = first
	box.text:SetText(string.format("Skottpeng att betala: %s till %s för %s.%s", ns.GoldText(first.gold), first.name,
		ns.ClassText(first.bounty.class, first.bounty.name), #debts > 1 and string.format(" (%d till)", #debts - 1) or ""))
	box:Show()
end

local function Changed()
	Refresh()
	if ns.RefreshWindow then ns.RefreshWindow() end
end

local function MarkPaid(debt)
	debt.bounty.paid = debt.bounty.paid or {}
	debt.bounty.paid[debt.name] = ns.Now()
end

-- Everything owed for a bounty, for gold handed over some other way.
function ns.MarkBountyPaid(id)
	for _, debt in ipairs(ns.Debts()) do
		if debt.bounty.id == id then
			MarkPaid(debt)
			ns.Print(string.format("%s till %s är markerat som betalt.", ns.GoldText(debt.gold), debt.name))
		end
	end
	Changed()
end

-- Fills in the letter the way Swedbank does for loans.
local function FillIn(debt)
	if not MailOpen() or not SendMailNameEditBox then return end
	if MailFrameTab_OnClick then MailFrameTab_OnClick(nil, 2) end
	SendMailNameEditBox:SetText(debt.name)
	if SendMailSubjectEditBox then SendMailSubjectEditBox:SetText("Skottpeng: " .. debt.bounty.name) end
	-- Gold to send, not C.O.D.
	if SendMailSendMoneyButton and not SendMailSendMoneyButton:GetChecked() then SendMailSendMoneyButton:Click() end
	local ok = MoneyInputFrame_SetCopper and SendMailMoney and pcall(MoneyInputFrame_SetCopper, SendMailMoney, debt.gold * COPPER)
	filled = debt
	ns.Print(string.format("brevet till %s är ifyllt%s. Kontrollera det och tryck Send.", debt.name,
		ok and " med " .. ns.GoldText(debt.gold) or ", men guldet får du skriva in själv: " .. ns.GoldText(debt.gold)))
end

local function BuildBox()
	box = CreateFrame("Frame", nil, MailFrame)
	box:SetSize(338, 58)
	box:SetPoint("TOPLEFT", MailFrame, "BOTTOMLEFT", 0, -34)   -- below its tabs
	box:SetClampedToScreen(true)
	box:EnableMouse(true)
	local back = box:CreateTexture(nil, "BACKGROUND")
	back:SetAllPoints()
	back:SetColorTexture(0.05, 0.05, 0.05, 0.9)
	Statskontoret.Rule(box, 0, 0, 0, 0.6)
	box.text = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	box.text:SetPoint("TOPLEFT", 8, -6)
	box.text:SetWidth(322)
	box.text:SetJustifyH("LEFT")
	local fill = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
	fill:SetSize(110, 20)
	fill:SetPoint("BOTTOMRIGHT", -6, 5)
	fill:SetText("Fyll i brevet")
	fill:SetScript("OnClick", function() if box.debt then FillIn(box.debt) end end)
	box.fill = fill
end

-- The debt a mail settles: the one filled in if it still fits (more gold is
-- fine), else one with exactly this amount.
local function Settles(recipient, copper)
	local name = (ns.Short(recipient) or ""):lower()
	local exact
	for _, debt in ipairs(ns.Debts()) do
		if debt.name:lower() == name then
			local due = debt.gold * COPPER
			if filled and filled.bounty == debt.bounty and filled.name == debt.name and copper >= due then return debt end
			if copper == due then exact = exact or debt end
		end
	end
	return exact
end

if SendMail then
	hooksecurefunc("SendMail", function(recipient)
		sending = nil
		if not ns.db then return end
		recipient = ns.Plain(recipient)
		local copper = ns.Plain(GetSendMailMoney and GetSendMailMoney())
		if type(recipient) ~= "string" or type(copper) ~= "number" then return end
		sending = Settles(strtrim(recipient), copper)
	end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "MAIL_SHOW", "MAIL_CLOSED", "MAIL_SEND_SUCCESS", "MAIL_FAILED" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event)
	if not ns.db then return end
	if event == "MAIL_SHOW" then
		if not ns.InOurGuild() or not MailFrame then return end
		-- After the game has shown its own window.
		C_Timer.After(0.1, function()
			if not box and MailOpen() then BuildBox() end
			Refresh()
		end)
	elseif event == "MAIL_SEND_SUCCESS" then
		if not sending then return end
		local debt = sending
		sending, filled = nil, nil
		MarkPaid(debt)
		ns.Print(string.format("skottpengen är betald: %s till %s.", ns.GoldText(debt.gold), debt.name))
		Changed()
	else
		sending = nil
		if event == "MAIL_CLOSED" then
			filled = nil
			if box then box:Hide() end
		end
	end
end)
