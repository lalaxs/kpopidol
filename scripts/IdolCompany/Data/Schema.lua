local Schema = {}
Schema.STATE_VERSION = 3

-- ===== 拆分出的数据域（接口兼容：子模块合并回 Schema 表）=====
local Merge = function(target, source)
    for k, v in pairs(source) do
        if target[k] == nil then target[k] = v end
    end
end
Merge(Schema, require("IdolCompany.Data.SchemaIdol"))
Merge(Schema, require("IdolCompany.Data.SchemaStaff"))
Merge(Schema, require("IdolCompany.Data.SchemaSong"))
Merge(Schema, require("IdolCompany.Data.SchemaTags"))
Merge(Schema, require("IdolCompany.Data.SchemaNormalize"))
Merge(Schema, require("IdolCompany.Data.SchemaState"))

return Schema
