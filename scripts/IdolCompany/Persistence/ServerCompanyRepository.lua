local ServerCompanyRepository = {}
ServerCompanyRepository.__index = ServerCompanyRepository

ServerCompanyRepository.STATE_KEY = "idol_company_state_v1"
ServerCompanyRepository.REVISION_KEY = "idol_company_revision_v1"
ServerCompanyRepository.SEASON_SCORE_PREFIX = "idol_company_popularity_"
ServerCompanyRepository.PUBLIC_PROFILE_KEY = "idol_company_public_profile_v1"
ServerCompanyRepository.OWNER_KEY = "idol_company_state_v1_owner"

function ServerCompanyRepository.New(cloud)
    local self = setmetatable({}, ServerCompanyRepository)
    self.cloud = cloud
    return self
end

function ServerCompanyRepository:Load(userId, events)
    if not self.cloud then
        if events and events.error then events.error(-1, "serverCloud unavailable") end
        return
    end
    self.cloud:BatchGet(userId)
        :Key(self.STATE_KEY)
        :Key(self.REVISION_KEY)
        :Fetch({
            ok = function(scores, iscores)
                local state = scores and scores[self.STATE_KEY] or nil
                local revision = iscores and tonumber(iscores[self.REVISION_KEY]) or 0
                if events and events.ok then events.ok(state, revision or 0) end
            end,
            error = function(code, reason)
                if events and events.error then events.error(code, reason) end
            end,
        })
end

function ServerCompanyRepository:Save(userId, state, revision, seasonId, seasonScore, publicProfile, events)
    if not self.cloud then
        if events and events.error then events.error(-1, "serverCloud unavailable") end
        return
    end
    if type(state) ~= "table" or type(revision) ~= "number"
        or revision < 0
        or type(state.persistence) ~= "table"
        or tonumber(state.persistence.revision) ~= revision
        or tonumber(state.persistence.expectedPreviousRevision) ~= math.max(0, revision - 1)
        or type(state.persistence.instanceId) ~= "string"
        or state.persistence.instanceId == ""
        or type(seasonId) ~= "string" or seasonId == ""
        or type(publicProfile) ~= "table"
        or type(publicProfile.competitionPoolId) ~= "string"
        or publicProfile.competitionPoolId == "" then
        if events and events.error then events.error(-2, "invalid persistence payload") end
        return
    end
    local transaction = self.cloud:BatchCommit("保存偶像公司权威状态")
    transaction:ScoreSet(userId, self.STATE_KEY, state)
    transaction:ScoreSet(userId, self.PUBLIC_PROFILE_KEY, publicProfile)
    transaction:ScoreSetInt(userId, self.REVISION_KEY, revision)
    transaction:ScoreSet(userId, self.OWNER_KEY, {
        instanceId = state.persistence.instanceId,
        sessionEpoch = state.persistence.sessionEpoch,
        revision = revision,
    })
    transaction:ScoreSetInt(userId, self.SEASON_SCORE_PREFIX .. seasonId .. "_" .. publicProfile.competitionPoolId, seasonScore)
    transaction:Commit({
        ok = function()
            if events and events.ok then events.ok() end
        end,
        error = function(code, reason)
            if events and events.error then events.error(code, reason) end
        end,
    })
end

function ServerCompanyRepository:ValidateLoadedState(state, revision)
    if type(state) ~= "table" then return true end
    local persistence = state.persistence
    if type(persistence) ~= "table" then return false, "missing persistence metadata" end
    if tonumber(persistence.revision) ~= tonumber(revision) then
        return false, "persistence revision mismatch"
    end
    if type(persistence.instanceId) ~= "string" or persistence.instanceId == "" then
        return false, "missing persistence instanceId"
    end
    return true
end

function ServerCompanyRepository:GetLeaderboardKey(seasonId, competitionPoolId)
    return self.SEASON_SCORE_PREFIX .. seasonId .. "_" .. competitionPoolId
end

return ServerCompanyRepository
