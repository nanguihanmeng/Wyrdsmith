local M = {}
local EPSILON = 1e-7

function M.New()
    return { hits = {}, first = 1, last = 0, drained = 0 }
end

function M.HasHits(queue)
    return queue.first <= queue.last
end

function M.Record(queue, before, after)
    queue.last = queue.last + 1
    queue.hits[queue.last] = { start = queue.drained + before, finish = queue.drained + after }
end

function M.Advance(queue, consumed, unqueued_age, loss, on_loss)
    local function discard_through(position)
        local hit = queue.hits[queue.first]
        while hit ~= nil and hit.finish < position do
            queue.hits[queue.first] = nil
            queue.first = queue.first + 1
            hit = queue.hits[queue.first]
        end
        return hit
    end

    -- Count the whole years paid by this frame's queue drain. Natural aging
    -- and the existing fraction come first, then queued damage in FIFO order.
    for year = math.floor(unqueued_age) + 1, math.ceil(loss) do
        local offset = year - unqueued_age
        if offset > consumed + EPSILON then
            break
        end
        local position = queue.drained + offset
        local hit = discard_through(position - EPSILON)
        if hit ~= nil and hit.start + EPSILON < position then
            local continued = hit.reported == true
            hit.reported = true
            on_loss(math.min(1, loss - (year - 1)), hit, continued)
        end
    end

    queue.drained = queue.drained + consumed
    discard_through(queue.drained + EPSILON)
end

return M
