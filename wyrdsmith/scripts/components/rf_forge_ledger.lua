local Tables = require("randomforge/history/ledger_tables")
local Pool = require("randomforge/history/ledger_pool")
local Recovery = require("randomforge/history/ledger_recovery")
local Terminal = require("randomforge/crafting/terminal_forge")

local Ledger = Class(function(self, inst)
    self.inst = inst
    self.serial = 0
    self.published_day = 0
    self.published = {}
    self.updates = {}
    self.candidates = {}
    self.outbox = {}
    self.outbox_sync = {}
    self.archive = {}
    self.submitted = {}
    self.recovery_pool = {}
    self.recovery = Recovery.New()
    self.recovery_sources = {}
    self.run_key = Recovery.RunKey(self)
    self.view_epoch = 0
    self.curve = Pool.Curve()
    self.synced_curve = nil
    self.candidate_revision = 0
end)

function Ledger:Today()
    return (self.inst.state.cycles or 0) + 1
end

function Ledger:SourceCheckpoint(shard)
    shard = tostring(shard)
    if self.recovery_sources[shard] == nil then
        self.recovery_sources[shard] = Recovery.New()
    end
    return self.recovery_sources[shard]
end

function Ledger:Queue(prefab, row)
    local group = Pool.Key(row)
    local recovered = self.recovery_pool[prefab] or {}
    if not Pool.Admit(recovered, row) then
        return false
    end
    self.recovery_pool[prefab] = recovered
    local pending = self.outbox[prefab] or {}
    if pending[group] == nil then
        local sync = self.outbox_sync[prefab] or {}
        sync[group] = { base = Recovery.Get(self.recovery, prefab, group) }
        self.outbox_sync[prefab] = sync
    end
    Pool.Admit(pending, row)
    self.outbox[prefab] = pending
    Recovery.Set(self.recovery, prefab, group, Recovery.List(recovered[group]))
    return true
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
    -- Another shard can still hold an item from before this shard restored its serial.
    local id = string.format("%s-%010d-%s", shard, serial, self.run_key)
    local row =
        Tables.Row(id, record.quality, record.strength, history.forger, history.day, today, elapsed, history.forger_id)
    if row == nil then
        return false
    end

    local changed
    if self.inst.ismastershard then
        changed = self:Receive(prefab, row)
    else
        changed = self:Queue(prefab, row)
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
    local archived = (self.archive[prefab] or {})[Pool.Key(row)]
    if not Tables.Passes(archived, row) then
        return false
    end
    for _, previous in ipairs(archived or {}) do
        if previous.id == row.id then
            return false
        end
    end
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
    local pending_sync = self.outbox_sync[prefab]
    local sync = pending_sync and pending_sync[group]
    local removed = false
    for index = #rows, 1, -1 do
        local id = rows[index].id
        if ids[id] then
            table.remove(rows, index)
            removed = true
            if sync and not (sync.ids and sync.ids[id]) then
                sync.offered = nil
            end
        end
    end
    if removed and sync then
        -- A receipt can leave a delta provable only from the last offered snapshot.
        sync.base = nil
        if #rows == 0 or sync.offered == nil then
            pending_sync[group] = nil
            if next(pending_sync) == nil then
                self.outbox_sync[prefab] = nil
            end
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
    local recovery_checkpoints = {}
    for shard, index in pairs(self.recovery_sources) do
        recovery_checkpoints[shard] = index.groups
    end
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
        synced_run = self.synced_run,
        recovery_pool = not self.inst.ismastershard and self.recovery_pool or nil,
        recovery_checkpoints = self.inst.ismastershard and recovery_checkpoints or nil,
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
        local checkpoints = type(data.recovery_checkpoints) == "table" and data.recovery_checkpoints or {}
        for shard, groups in pairs(checkpoints) do
            if Tables.ValidID(shard) then
                self.recovery_sources[shard] = Recovery.New(groups)
            end
        end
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
        self.synced_run = Recovery.ValidDigest(data.synced_run) and data.synced_run or nil
        local shard = TheShard:GetShardId()
        local function keep_local(prefab, rows)
            local pool = self.recovery_pool[prefab] or {}
            for _, row in ipairs(rows) do
                if Recovery.FromShard(row, shard) then
                    Pool.Admit(pool, row)
                end
            end
            if next(pool) then
                self.recovery_pool[prefab] = pool
            end
        end
        for _, pools in ipairs({ Pool.Read(data.recovery_pool), self.outbox }) do
            for prefab, groups in pairs(pools) do
                for _, rows in pairs(groups) do
                    keep_local(prefab, rows)
                end
            end
        end
        if data.recovery_pool == nil then
            for _, boards in ipairs({ self.published, self.candidates }) do
                for prefab, rows in pairs(boards) do
                    keep_local(prefab, rows)
                end
            end
        end
        self.recovery = Recovery.FromPool(self.recovery_pool)
    end
end

return Ledger
