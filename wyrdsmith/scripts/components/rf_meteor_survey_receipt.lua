local Receipt = Class(function(self, inst)
    self.inst = inst
end)

function Receipt:Record(snapshot)
    self.snapshot = { shard = snapshot.shard, sea = snapshot.sea, rows = snapshot.rows }
end

function Receipt:Read()
    if self.snapshot == nil then
        return nil
    end
    local snapshot = self.snapshot
    return {
        shard = snapshot.shard,
        sea = snapshot.sea,
        rows = snapshot.rows,
        local_map = snapshot.shard == tostring(TheShard:GetShardId()),
    }
end

function Receipt:OnSave()
    return self.snapshot
end

function Receipt:OnLoad(data)
    if type(data.shard) == "string" and type(data.rows) == "table" then
        self:Record(data)
    end
end

return Receipt
