local Tables = require("randomforge/history/ledger_tables")
local Pool = require("randomforge/history/ledger_pool")
local Terminal = require("randomforge/crafting/terminal_forge")

local Ledger = Class(function(self, inst)
    self.inst = inst
    self.serial = 0
    self.published_day = 0
    self.published = {}
    self.updates = {}
    self.candidates = {}
    self.outbox = {}
    self.archive = {}
    self.submitted = {}
    self.curve = Pool.Curve()
    self.synced_curve = nil
    self.candidate_revision = 0
end)

function Ledger:Today()
    return (self.inst.state.cycles or 0) + 1
end

function Ledger:Record(item, from_reforge)
    local identity = item.components.rf_identity
    local record = identity and identity.record
    if record == nil or identity:IsQuarantined() or record.ledger_id or record.terminal_forge then
        return false
    end
    local history = item.components.rf_history
    history = history and history.record
    -- Older builds also wrote ledger_checked for failed attempts. Only an ID proves submission.
    if history == nil or not history.complete then
        return false
    end
    local prefab = Tables.Board(item.prefab)
    -- Old terminal forge items share the ordinary source flag and are always 8/10.
    if from_reforge and record.quality == 8 and record.strength == 10 and Terminal.HasRecipe(prefab) then
        record.ledger_checked = true
        return false
    end

    local shard = tostring(TheShard:GetShardId() or "0")
    local today = self:Today()
    local elapsed = self.inst.state.time
    elapsed = type(elapsed) == "number" and elapsed >= 0 and elapsed < 1 and elapsed or 0
    local serial = self.serial + 1
    local id = string.format("%s-%010d", shard, serial)
    local row =
        Tables.Row(id, record.quality, record.strength, history.forger, history.day, today, elapsed, history.forger_id)
    if row == nil then
        return false
    end

    local changed
    if self.inst.ismastershard then
        changed = self:Receive(prefab, row)
    else
        local pool = self.outbox[prefab] or {}
        changed = Pool.Admit(pool, row)
        if changed then
            self.outbox[prefab] = pool
        end
    end
    self.serial = serial
    record.ledger_id = id
    record.ledger_day = today
    if from_reforge then
        record.ledger_checked = true
    end
    if changed then
        if self.inst.ismastershard and self.on_candidate then
            self.on_candidate(prefab)
        elseif not self.inst.ismastershard and self.flush then
            self.flush()
        end
    end
    return true
end

function Ledger:Receive(prefab, row)
    local pool = self.submitted[prefab] or {}
    if not Pool.Admit(pool, row) then
        return false
    end
    self.submitted[prefab] = pool
    local rows = self.candidates[prefab]
    if rows == nil then
        rows = Tables.ReadRows(self.published[prefab])
        self.candidates[prefab] = rows
    end
    return Tables.Admit(rows, row)
end

function Ledger:Acknowledge(prefab, group, ids)
    local pool = self.outbox[prefab]
    local rows = pool and pool[group]
    if rows == nil then
        return
    end
    for index = #rows, 1, -1 do
        if ids[rows[index].id] then
            table.remove(rows, index)
        end
    end
    if #rows == 0 then
        pool[group] = nil
        if next(pool) == nil then
            self.outbox[prefab] = nil
        end
    end
end

function Ledger:Publish()
    local today = self:Today()
    self.first_day = self.first_day or today
    local due = Tables.NextPublication(self.first_day, self.published_day, today)
    if due == nil then
        return nil
    end
    self.updates = {}
    for prefab, pool in pairs(self.submitted) do
        local archived = self.archive[prefab] or {}
        Pool.Merge(archived, pool)
        self.archive[prefab] = archived
        local rows = self.candidates[prefab]
        if not Tables.SameRanking(self.published[prefab], rows) then
            self.updates[prefab] = true
        end
        self.published[prefab] = rows
    end
    self.candidates = {}
    self.submitted = {}
    self.candidate_revision = 0
    self.published_day = due
    return due
end

function Ledger:Status(item)
    local identity = item.components.rf_identity
    local record = identity and not identity:IsQuarantined() and identity.record
    if not record or record.terminal_forge then
        return nil
    end
    if record.ledger_id == nil then
        return "unrecorded"
    end
    for index, row in ipairs(self.published[Tables.Board(item.prefab)] or {}) do
        if row.id == record.ledger_id then
            return index
        end
    end
    local board = Tables.Board(item.prefab)
    for _, row in ipairs(self.candidates[board] or {}) do
        if row.id == record.ledger_id then
            return "pending"
        end
    end
    for _, row in ipairs((self.outbox[board] or {})[Pool.Key(record)] or {}) do
        if row.id == record.ledger_id then
            return "pending"
        end
    end
    return "outside"
end

function Ledger:OnSave()
    return {
        schema = 2,
        serial = self.serial,
        first_day = self.first_day,
        published_day = self.published_day,
        published = self.published,
        updates = self.updates,
        noticed_day = self.noticed_day,
        candidates = self.candidates,
        outbox = self.outbox,
        archive = self.archive,
        submitted = self.submitted,
        curve = self.inst.ismastershard and self.curve or self.synced_curve,
        candidate_revision = self.candidate_revision,
    }
end

function Ledger:OnLoad(data)
    if type(data) ~= "table" or (data.schema ~= 1 and data.schema ~= 2) then
        return
    end
    self.serial = Tables.ValidDay(data.serial) and data.serial or 0
    self.first_day = Tables.ValidDay(data.first_day) and data.first_day or nil
    self.published_day = Tables.ValidDay(data.published_day) and data.published_day or 0
    self.noticed_day = Tables.ValidDay(data.noticed_day) and data.noticed_day or nil
    self.published = Tables.ReadBoards(data.published)
    self.updates = Tables.ReadUpdates(data.updates)
    self.candidates = Tables.ReadBoards(data.candidates)
    local legacy = data.schema == 1
    self.outbox = Pool.Read(not legacy and data.outbox, legacy and data.outbox)
    self.candidate_revision = Tables.ValidDay(data.candidate_revision) and data.candidate_revision or 0
    if self.inst.ismastershard then
        local previous = type(data.published) == "table" and data.published or {}
        self.archive = Pool.Read(data.archive, data.published)
        self.submitted = Pool.Read(data.submitted, legacy and data.candidates)
        for prefab, pool in pairs(self.archive) do
            local rows = Pool.Top(pool)
            if data.curve ~= self.curve and not Tables.SameRanking(rows, previous[prefab]) then
                self.updates[prefab] = true
            end
            self.published[prefab] = rows
        end
        for prefab, pool in pairs(self.submitted) do
            self.candidates[prefab] = Pool.Top(self.archive[prefab], pool)
        end
    else
        self.synced_curve = type(data.curve) == "string" and data.curve or nil
    end
end

return Ledger
