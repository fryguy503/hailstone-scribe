-- Share Modern's palette, fonts, hit testing and icon renderer with the client.
local T = dofile("lib/theme.lua")
local style = dofile("lib/style.lua")
local C, F, API = T.color, T.font, hs.UI
local v, q, revision, plugin, dirty = nil, {}, nil, nil, true
local x0, y0, scale
local pages = {}
local removal
local teal = {0.36,0.84,0.54,1}
local orange = {1,0.64,0.40,1}
local words = {"Can learn","Already known","Learn later","Ineligible","Stale","Unknown"}
local colors = {["Can learn"]=teal, ["Already known"]=C.accent, Known=C.accent,
    ["Learn later"]=C.gold, Missing=C.gold, Ineligible=C.muted, Stale=orange, Unknown=C.faint}
local tabs = {{"inspector","Scroll Inspector",163,"scroll"},{"book","Spellbook",135,"book"},
    {"shop","Shopping List",180,"cart"},{"characters","Characters",148,"people"}}
local bright = {primary=true}
local danger = {danger=true}
local disabled = {enabled=false}

local function age(at)
    if not at or at > v.now then return "Unknown" end
    local t = v.now - at
    if t < 60 then return "Now" end
    if t < 3600 then return (t // 60) .. "m ago" end
    if t < 86400 then return (t // 3600) .. "h ago" end
    return (t // 86400) .. "d ago"
end
local function coins(n)
    if not n then return "Unknown" end
    if n == 0 then return "Free" end
    local line = ""
    for _, part in ipairs({{1000,"pp"},{100,"gp"},{10,"sp"},{1,"cp"}}) do
        if n >= part[1] then
            line = line .. (n // part[1]) .. " " .. part[2] .. " "
            n = n % part[1]
        end
    end
    return line
end
local function class(id, short)
    return API.character.ClassName(id, short or false) or ("Class " .. id)
end
local function rank(n)
    if not n or n < 0 then return "Unknown" end
    if n == 0 then return "Unranked" end
    return "Rank " .. n
end
local function point(x,y) return x0 + x*scale, y0 + y*scale end
local function text(x,y,label,color,font,width,align)
    local a,b = point(x,y)
    label, font = tostring(label or ""), font or F.small
    if width then label = T.Fit(label, width*scale, font) end
    T.Text(a,b,label,color or C.text,font,align)
end
local function rect(x,y,w,h,c,alpha,radius)
    local a,b = point(x,y)
    ui.DrawRectFilled(a,b,a+w*scale,b+h*scale,c[1],c[2],c[3],alpha,(radius or 0)*scale)
end
local function hover(tip)
    if ui.IsItemHovered() then ui.SetTooltip(tip) end
end
local function button(id,x,y,w,h,label,opts)
    local a,b = point(x,y)
    return T.Button("##s_"..id,a,b,a+w*scale,b+h*scale,scale,label,opts)
end
local function rowHit(id,x,y,w,h,index,selected)
    local a,b = point(x,y)
    local click = T.Hit("##s_"..id,a,b,a+w*scale,b+h*scale,false)
    if selected then
        rect(x,y,w,h,C.accent,0.18,4)
        rect(x,y,3,h,C.accent,0.95,2)
    elseif ui.IsItemHovered() then rect(x,y,w,h,C.ink,0.09,4)
    elseif index and index%2 == 0 then rect(x,y,w,h,C.ink,0.035,2) end
    return click
end
local function icon(x,y,size,r)
    local a,b = point(x,y)
    local t,u,w,j,k
    if r.icon and r.icon >= 0 then t,u,w,j,k = API.spells.Icon(r.icon) end
    if not t and r.itemIcon then t,u,w,j,k = API.assets.ItemIcon(r.itemIcon) end
    if not T.Icon(a,b,size*scale,scale,t,u,w,j,k,C.good) then
        text(x+size/2,y+size/2-8,"?",C.muted,F.normal,nil,"center")
    end
end
-- The pack's small fonts need not include an icon font.
local paths = {
    ["Can learn"] = {{7,0,9,5,14,7,9,9,7,14,5,9,0,7,5,5,7,0}},
    ["Already known"] = {{3,7,6,10,11,4}},
    ["Learn later"] = {{7,3,7,7,10,9}},
    Ineligible = {{2,12,12,2}},
    Stale = {{7,0,14,13,0,13,7,0},{7,5,7,8},{7,10,7,11}},
    Unknown = {{5,5,6,4,9,4,9,6,7,8},{7,10,7,11}},
    Missing = {{4,7,10,7}},
    cart = {{0,1,2,1,4,10,12,10,14,4,3,4},{5,12,5,14},{11,12,11,14}},
    scroll = {{1,10,10,10,10,12,12,13,13,12,13,3,12,1,4,1,3,2,3,10},{1,10,1,12,2,13,12,13},{5,4,10,4},{5,7,9,7}},
    book = {{7,3,4,2,0,2,0,12,4,12,7,13,10,12,14,12,14,2,10,2,7,3,7,13}},
    bag = {{1,5,13,5,13,13,1,13,1,5},{4,5,4,3,6,1,8,1,10,3,10,5}},
    people = {{0,13,1,10,5,9,9,10,10,13},{3,3,5,1,7,3,7,5,5,7,3,5,3,3},{10,2,12,3,12,6,10,7},{11,9,14,11,14,13}},
}
paths.Known = paths["Already known"]
local function symbol(key,x,y,c,ring)
    local a,b = point(x,y)
    if ring then ui.DrawCircle(a+7*scale,b+7*scale,6.5*scale,c[1],c[2],c[3],1,scale) end
    for _,line in ipairs(paths[key]) do
        for i=1,#line-2,2 do
            ui.DrawLine(a+line[i]*scale,b+line[i+1]*scale,a+line[i+2]*scale,b+line[i+3]*scale,
                c[1],c[2],c[3],1,1.35*scale)
        end
    end
end
local function badge(x,y,status)
    local color = colors[status] or C.text
    symbol(status,x,y,color,status~="Can learn" and status~="Stale")
    text(x+21,y,status,color)
end
local function changed()
    q.page, q.rosterPage, dirty = 1, 1, true
end
local function field(key,x,y,w,hint,numeric)
    ui.SetCursorScreenPos(point(x,y))
    ui.SetNextItemWidth(w*scale)
    local value, edit = ui.InputTextWithHint("##scribe_"..key, hint, tostring(q[key] or ""),numeric and 4 or 96)
    if edit then
        if numeric then value = tonumber(value:match("^%d%d?%d?$")) end
        q[key] = value
        changed()
    end
end
local function combo(key,x,y,w,default,choices,label)
    local current = q[key]
    local function title(value)
        if value == nil then return default end
        return label and label(value) or tostring(value)
    end
    ui.SetCursorScreenPos(point(x,y))
    ui.SetNextItemWidth(w*scale)
    local edited = false
    if ui.BeginCombo("##scribe_"..key,title(current)) then
        for i = default and 0 or 1, #choices do
            local value = choices[i]
            if ui.Selectable(title(value).."##"..i,value==current) then
                q[key], edited = value, true
                if key=="status" then q.rosterPage,dirty=1,true else changed() end
            end
        end
        ui.EndCombo()
    end
    return edited
end
local function go(tab,person,r)
    removal = nil
    pages[q.tab] = q
    local nextQ = pages[tab] or {tab=tab}
    if person then nextQ = {tab=tab,character=person,kind="Missing"}
    elseif r then nextQ = {tab=tab,selected=r.id,locate=r.id,source=not r.observed and "Catalog" or nil}
    elseif tab == "book" and not pages.book then nextQ.kind = "Missing" end
    nextQ.session,nextQ.focus = q.session,q.focus
    q,dirty = nextQ,true
end
local function pager(x,y,w,key,n,last)
    if last < 2 then return end
    if button(key.."prev",x,y,26,23,"<",n<=1 and disabled or nil) then q[key],dirty=n-1,true end
    text(x+w/2,y+4,n.." / "..last,C.muted,F.small,nil,"center")
    if button(key.."next",x+w-26,y,26,23,">",n>=last and disabled or nil) then q[key],dirty=n+1,true end
end
local function action(name,id)
    plugin.action(q.session,name,id)
end
local function toggle(r,x,y,w,key)
    if button("list"..key,x,y,w,26,r.qty and "On list" or w>100 and "+  Add to list" or "+  Add",
        not r.qty and bright or nil) then action("toggle",r.id) end
    hover(r.qty and "Remove from shopping list" or "Add a copy to the shopping list")
end
local function header(x,y,w,cols)
    rect(x,y,w,27,C.ink,0.07,4)
    for _, col in ipairs(cols) do text(x+col[1],y+6,col[2],C.muted,F.tiny) end
end
local function stock(r)
    local alts = r.alts
    if not alts or #alts == 0 then return "None seen" end
    local a = alts[1]
    return a.name.." x"..a.count.."   "..age(a.at)..(#alts>1 and "   +"..(#alts-1) or "")
end
local function stockTip(r)
    if not ui.IsItemHovered() then return end
    local tip = {r.name .. "   #" .. r.id, (r.discipline and "Discipline    " or "")..rank(r.rank)}
    if r.vendor then
        local m = r.vendor
        tip[#tip+1] = m.name.." · "..m.zone.." · "..age(m.at)
        tip[#tip+1] = "Unit price  "..coins(m.price).."   Stock  "..(m.qty or "--")
    end
    for _, a in ipairs(r.alts or {}) do tip[#tip+1] = a.name.." x"..a.count.."   "..age(a.at) end
    ui.SetTooltip(table.concat(tip,"\n"))
end

local function itemName(r,x,y,width)
    text(x,r.discipline and y-8 or y,r.name,r.done and C.faint or C.text,F.small,width)
    if r.discipline then text(x,y+9,"Discipline",C.heading,F.tiny) end
end

local function inspector()
    text(6,53,"Library  "..v.count,C.text,F.normal)
    combo("source",126,50,132,"Seen here",{"Catalog","In bags","Alt stock","Vendors"})
    field("search",4,82,254,"Search by name or ID")
    rect(270,45,1,506,C.ink,0.16)
    for i,r in ipairs(v.rows) do
        local y = 112 + (i-1)*40
        if rowHit("item"..i,3,y,257,40,nil,r.id==v.detail.id) then
            q.selected, q.status, q.rosterPage, dirty = r.id, nil, 1, true
        end
        stockTip(r)
        icon(10,y+4,32,r)
        itemName(r,50,y+12,183)
        if r.qty then symbol("cart",235,y+12,C.accent) end
    end
    pager(7,522,247,"page",v.page,v.pages)
    local d = v.detail
    if not d then
        text(310,183,"No matches found",C.heading,F.large)
        text(310,220,"Inspect a scroll or tome, visit a merchant or choose Catalog to browse.",C.muted)
        if button("catalog",310,262,156,28,"Browse catalog",bright) then
            q.source,q.search="Catalog",nil
            changed()
        end
        return
    end
    icon(289,51,68,d)
    text(371,56,d.name,C.text,F.large,426)
    local names = {}
    for i,n in ipairs(d.levels or {}) do
        if n>0 and n<255 then names[#names+1] = class(i,true).." "..n end
    end
    local levels = #names>0 and table.concat(names,"   ·   ") or "No class information"
    text(371,86,levels,C.muted,F.small,435)
    local kind = d.discipline and "Discipline    " or ""
    text(371,105,kind.."#"..d.id.."    "..rank(d.rank)..(d.observed and "" or "    Catalog only"),C.heading,F.tiny,435)
    toggle(d,825,69,126,"selected")
    rect(287,135,665,1,C.ink,0.16)
    text(288,151,"Who needs this?",C.text,F.normal)
    pager(547,148,135,"rosterPage",v.rosterPage,v.rosterPages)
    combo("status",790,148,162,"All characters",words)
    header(286,182,667,{{10,"Character"},{156,"Class"},{273,"Level"},{339,"Req."},{406,"Status"},{570,"Checked"}})
    for i,p in ipairs(v.people) do
        local y = 209 + (i-1)*33
        if rowHit("person"..i,286,y,667,33,i) then go("book",p.name) end
        hover("Open "..p.name.."'s spellbook")
        text(296,y+9,p.name..(p.name==v.me and " (You)" or ""),C.text,F.small,137)
        text(442,y+9,class(p.class),T.ClassColor(p.class) or C.heading,F.small,110)
        text(559,y+9,p.level)
        text(625,y+9,p.required or "--",C.muted)
        badge(692,y+9,p.status)
        text(856,y+9,age(p.at),C.muted)
        text(935,y+8,">",C.faint)
    end
    if #v.people == 0 then text(298,240,"No characters match this status.",C.muted) end
    if #v.characters == 1 then
        text(296,311,"Run Scribe on another character here to compare their saved book.",C.muted)
    end
    rect(287,486,665,64,C.ink,0.055,6)
    if rowHit("source",287,486,665,64) then go("shop") end
    stockTip(d)
    symbol("cart",301,495,C.heading)
    text(323,495,"Vendor",C.heading)
    text(301,519,d.vendor and d.vendor.name.."   "..coins(d.vendor.price) or "Not seen",C.text,F.small,249)
    rect(556,498,1,39,C.ink,0.16)
    symbol("bag",575,495,C.heading)
    text(597,495,"In bags",C.heading)
    text(575,519,d.bags or "Unknown")
    rect(686,498,1,39,C.ink,0.16)
    symbol("people",706,495,C.heading)
    text(728,495,"Alt stock",C.heading)
    text(706,519,stock(d),C.text,F.small,236)
end

local function spellbook()
    local chars, classes, used = {}, {}, {}
    for _, person in ipairs(v.characters) do
        if not q.role or person.class == q.role then chars[#chars+1] = person.name end
        if not used[person.class] then
            used[person.class] = true
            classes[#classes+1] = person.class
        end
    end
    q.character = q.character or v.character
    if combo("character",5,56,168,nil,chars) then q.kind="Missing" end
    if combo("role",182,56,144,"All classes",classes,class) and q.role and q.role ~= v.class then
        for _, p in ipairs(v.characters) do
            if p.class==q.role then q.character,q.kind=p.name,"Missing"; break end
        end
    end
    text(7,92,class(v.class).."   Level "..v.level.."     Book · "..age(v.bookAt),C.muted,F.small,319)
    text(370,48,v.noCombat and "Spellbook only" or "Spells and disciplines",C.heading,F.normal)
    if v.unavailable or v.total==0 then
        text(370,82,v.unavailable and (v.unavailable.." book · missing entries cannot be confirmed") or "No entries indexed yet",C.muted)
    else
        local fraction = v.actual / v.total
        text(946,48,math.floor(100*fraction+0.5).."%",C.text,F.normal,nil,"right")
        rect(370,77,576,8,C.ink,0.1,4)
        if fraction > 0 then rect(370,77,576*fraction,8,C.accent,0.94,4) end
        text(370,93,v.actual.." / "..v.total.." known through level "..v.level,C.muted)
        text(946,93,(v.total-v.actual).." missing",C.muted,F.small,nil,"right")
    end
    rect(3,121,949,1,C.ink,0.15)
    field("search",5,136,207,"Search spells and disciplines")
    if not v.unavailable then combo("kind",221,136,123,"All statuses",{"Missing","Known","Learn later"}) end
    combo("rank",353,136,118,"All ranks",v.ranks,rank)
    text(487,140,"Level",C.muted)
    field("lo",530,136,51,"1",true)
    text(587,140,"-",C.muted)
    field("hi",600,136,51,"254",true)
    if button("coverage",663,134,172,25,v.query.observed and "Observed spells" or "Class catalog") then
        q.observed = not q.observed
        changed()
    end
    hover("Switch between the class catalog and entries seen on this server. Some entries may be unobtainable.")
    if button("reset",846,134,105,25,"Reset") then
        q.search,q.lo,q.hi,q.kind,q.rank,q.role,q.observed=nil,nil,nil,nil,nil,nil,nil
        changed()
    end
    header(3,175,948,{{10,"Name"},{302,"Rank"},{411,"Level"},{477,"Status"},{605,"In bags"},{689,"Unit price"},{835,"Shopping list"}})
    if rowHit("sort",3,175,453,27) then q.byName=not q.byName; changed() end
    text(q.byName and 55 or 453,181,"^",C.accent)
    for i,r in ipairs(v.rows) do
        local y = 202 + 33*(i-1)
        if rowHit("book"..i,3,y,824,33,i) then go("inspector",nil,r) end
        stockTip(r)
        icon(10,y+2,29,r)
        text(47,y+9,r.name,C.text,F.small,r.discipline and 167 or 249)
        if r.discipline then
            rect(220,y+6,75,21,C.accent,0.13,4)
            text(257,y+9,"Discipline",C.heading,F.tiny,71,"center")
        end
        text(305,y+9,rank(r.rank),C.muted)
        text(414,y+9,r.level)
        badge(480,y+9,r.status)
        text(608,y+9,r.bags or "?")
        text(692,y+9,coins(r.vendor and r.vendor.price),r.vendor and C.gold or C.muted,F.small,127)
        toggle(r,837,y+3,106,i)
    end
    if #v.rows==0 then
        text(12,228,(q.lo or 1)>(q.hi or 254) and "Minimum level exceeds maximum." or "No matching entries.",C.muted)
    end
    text(7,543,v.noCombat and ("Run Scribe on "..v.character.." to check Combat Abilities.") or
        (v.count.." entries   ·   Exact spell IDs"),v.noCombat and C.gold or C.muted,F.tiny,725)
    pager(756,537,190,"page",v.page,v.pages)
end

local function shop()
    if button("my",4,51,117,28,"My list ("..v.listCount..")",not q.browse and bright or nil) then
        q.browse,q.search,q.vendor=false,nil,nil; changed()
        return
    end
    if button("vendors",127,51,158,28,"Browse vendors",q.browse and bright or nil) then
        q.browse,q.search,q.vendor=true,nil,nil; changed()
        return
    end
    field("search",319,54,272,"Search scrolls and tomes")
    if q.browse then combo("vendor",604,54,346,"All vendors",v.vendors)
    else text(948,58,"Best price seen per item",C.muted,F.small,nil,"right") end
    header(3,94,948,{{9,q.browse and "Item" or "Done"},{57,q.browse and "" or "Item"},{272,"Vendor"},
        {449,"Unit price"},{583,"Bags"},{638,"Alt stock · last seen"},{800,q.browse and "Stock" or "Qty"},{881,q.browse and "List" or "Need"}})
    for i,r in ipairs(v.rows) do
        local y = 121 + 47*(i-1)
        local left = q.browse and 9 or 59
        if rowHit("shop"..i,left,y,783-left,47,i) then go("inspector",nil,r) end
        stockTip(r)
        if not q.browse then
            if button("done"..i,15,y+11,24,24,r.done and "X" or "",r.done and bright or nil) then action("done",r.id) end
            hover("Mark this row collected")
        end
        icon(left+1,y+7,32,r)
        itemName(r,left+41,y+15,223-left)
        local m = r.vendor
        if m then
            text(275,y+6,m.name,C.text,F.small,169)
            text(275,y+25,m.zone.." · "..age(m.at),C.muted,F.tiny,169)
        else text(275,y+15,"Not seen",C.muted) end
        text(452,y+15,coins(m and m.price),m and C.gold or C.muted,F.small,129)
        text(586,y+15,r.bags or "?")
        local a = r.alts and r.alts[1]
        if a then
            text(641,y+6,a.name.." x"..a.count..(#r.alts>1 and "   +"..(#r.alts-1) or ""),C.text,F.small,138)
            text(641,y+25,age(a.at),v.now-a.at>=86400 and orange or C.muted,F.tiny)
        else text(641,y+15,"None seen",C.muted) end
        if q.browse then
            text(805,y+15,m.qty or "--",C.muted)
            toggle(r,851,y+10,95,i)
        else
            if button("less"..i,786,y+12,22,22,"-",r.qty==1 and disabled or nil) then action("less",r.id) end
            text(824,y+15,r.qty,C.text,F.small,nil,"center")
            if button("more"..i,840,y+12,22,22,"+",r.qty==99 and disabled or nil) then action("more",r.id) end
            text(888,y+15,r.need,r.need==0 and teal or C.text)
            if button("remove"..i,921,y+11,24,24,"x") then action("toggle",r.id) end
            hover("Remove from list")
        end
    end
    if #v.rows==0 then
        text(13,153,q.browse and "No matching offers. Visit a merchant with scrolls or tomes to record prices." or
            "No matching items. Add items in the inspector, spellbook or vendor browser.",C.muted)
    end
    rect(5,504,943,1,C.ink,0.15)
    text(9,517,"Full list estimate",C.heading,F.normal)
    text(9,539,"Carried and checked copies excluded",C.muted,F.tiny)
    text(337,520,v.need.." to buy",C.text,F.normal)
    text(440,518,(v.cost==0 and "0 pp" or coins(v.cost)),C.gold,F.large,200)
    if v.missingPrice>0 then text(440,542,"+ "..v.missingPrice.." unpriced",orange,F.tiny) end
    pager(756,520,190,"page",v.page,v.pages)
end

local characterColumns = {{10,"Character"},{207,"Class"},{357,"Level"},{434,"Book checked"},{569,"Bags checked"}}
local function canConfirm()
    if dirty or v.readOnly or removal.name==v.me or removal.me~=v.me or removal.server~=v.server
        or removal.search~=q.search or removal.page~=v.page then return false end
    -- A refreshed page can reorder the rows or replace an old observation.
    for _, p in ipairs(v.rows) do
        if p.name==removal.name then return p.bookAt==removal.bookAt and p.bagsAt==removal.bagsAt end
    end
    return false
end

local function characters()
    field("search",5,53,268,"Search characters by name")
    text(295,56,v.count..(v.count==1 and " character" or " characters"),C.heading,F.normal)
    pager(756,53,190,"page",v.page,v.pages)
    if removal and not canConfirm() then removal=nil end
    header(3,94,948,characterColumns)
    for i,p in ipairs(v.rows) do
        local y = 121 + 43*(i-1)
        local active = p.name==v.me
        local selected = removal and removal.name==p.name
        if rowHit("character"..p.name,3,y,692,43,i,selected) then go("book",p.name); return end
        text(13,y+14,p.name..(active and " (You)" or ""),C.text,F.small,188)
        text(210,y+14,class(p.class),T.ClassColor(p.class) or C.heading,F.small,141)
        text(360,y+14,p.level)
        text(437,y+14,age(p.bookAt),C.muted)
        text(572,y+14,age(p.bagsAt),C.muted)
        if button("openBook"..p.name,705,y+8,117,27,"Spellbook") then go("book",p.name); return end
        if active or v.readOnly or selected then
            text(890,y+14,active and "Current" or selected and "Review below" or "Read only",
                active and teal or selected and orange or C.faint,F.small,nil,"center")
        elseif button("removeCharacter"..p.name,838,y+8,105,27,"Remove") then
            removal = {name=p.name,bookAt=p.bookAt,bagsAt=p.bagsAt,me=v.me,server=v.server,
                search=q.search,page=v.page, title="Remove "..p.name.." from Scribe?",
                restore="Run Scribe on "..p.name.." again to add them back."}
        end
    end
    if #v.rows==0 then text(13,152,"No matching characters.",C.muted) end
    if removal then
        local name = removal.name
        rect(3,475,948,82,orange,0.085,6)
        rect(3,475,3,82,orange,0.9,2)
        text(18,484,removal.title,orange,F.normal,660)
        text(18,509,"This clears only Scribe's saved book and bag data. Your game character stays intact.",C.text,F.small,660)
        text(18,531,removal.restore,C.muted,F.small,660)
        if button("cancelRemove",698,501,106,30,"Cancel") then
            removal=nil
        elseif button("confirmRemove"..name,815,501,120,30,"Remove",danger) then
            local reviewed = removal
            removal=nil
            plugin.action(q.session,"removeCharacter",name,reviewed.bookAt,reviewed.bagsAt)
        end
    else
        rect(5,478,943,1,C.ink,0.15)
        symbol("people",13,501,C.heading)
        text(36,500,"Characters on "..v.server,C.heading,F.normal,903)
        text(13,529,"Run Scribe on another character here to include their spellbook and bags.",C.muted)
    end
end

local hints = {
    inspector="Select a character to view their book. Inspect a scroll or tome to select it.",
    book="The class catalog includes spells and disciplines. Choose Observed spells to limit results to this server.",
    shop="Prices and stock are last seen. Alt copies are not deducted. Hover a row for details.",
    characters="Select a character to open their spellbook. You can only remove other characters from Scribe."
}
local function body()
    local x = 3
    local original = q.tab
    for _, t in ipairs(tabs) do
        local active = original==t[1]
        if rowHit("tab"..t[1],x,0,t[3],32,nil,active) and not active then go(t[1]) end
        rect(x,0,t[3],32,active and C.accent or C.ink,active and 0.12 or 0.055,4)
        symbol(t[4],x+14,8,active and C.heading or C.muted)
        text(x+t[3]/2+9,8,t[2]..(t[1]=="shop" and "  "..v.listCount or ""),active and C.text or C.muted,F.small,nil,"center")
        x = x+t[3]+5
    end
    text(947,8,v.me.."    ·    "..v.server,C.heading,F.small,937-x,"right")
    rect(3,32,948,1,C.accent,0.38)
    if original~=q.tab then return end
    if original=="inspector" then inspector()
    elseif original=="book" then spellbook()
    elseif original=="characters" then characters()
    else shop() end
    rect(3,567,948,1,C.ink,0.14)
    text(7,580,v.error or hints[original],v.error and orange or C.muted,F.tiny,702)
    if v.progress<100 then text(722,580,"Index "..v.progress.."%",C.accent,F.tiny) end
    if button("refresh",843,573,106,23,"Refresh") then action("refresh") end
end

return function(p)
    plugin = p
    local rev = plugin.revision()
    if not rev then revision,removal=nil,nil; return end
    if rev~=revision or dirty then
        local nextView = plugin.view(q)
        if not nextView then removal=nil; return end
        if q.session~=nextView.query.session then pages,removal={},nil end
        if nextView.query.tab~="characters" then removal=nil end
        v,q,revision,dirty = nextView,nextView.query,rev,false
    end
    local io = ui.GetIO()
    local s = io.uiScale or 1
    scale = math.min(s,io.width/980,io.height/640)
    local w,h = 980*scale,640*scale
    style.Push()
    ui.SetNextWindowPos((io.width-w)/2,(io.height-h)/2,ui.Cond.FirstUseEver)
    ui.SetNextWindowSize(w,h,ui.Cond.Always)
    local shown,open = ui.Begin("Scribe    /scribe###Scribe",true,ui.WindowFlags.NoResize)
    if shown then
        ui.SetWindowFontScale(scale/s)
        x0,y0 = ui.GetCursorScreenPos()
        body()
    end
    ui.End()
    style.Pop()
    if open==false then removal=nil; action("close") end
    return q.session
end
