-- Floating Pins for KOReader. All coordinates used for persistence are relative.
local UI = require("ui/uimanager")
local Screen = require("device").screen
local BB = require("ffi/blitbuffer")
local Container = require("ui/widget/container/widgetcontainer")
local Input = require("ui/widget/container/inputcontainer")
local Viewer = require("ui/widget/imageviewer")
local Image = require("ui/widget/imagewidget")
local Text = require("ui/widget/textwidget")
local Font = require("ui/font")
local Info = require("ui/widget/infomessage")
local Confirm = require("ui/widget/confirmbox")
local Geom = require("ui/geometry")
local Data = require("datastorage")
local Event = require("ui/event")
local lfs = require("libs/libkoreader-lfs")
local log = require("logger")
local Pins = Container:extend{ name = "floatingpins", is_doc_only = true }
local Gallery = Input:extend{ modal = true }
local floor, min, max = math.floor, math.min, math.max
local black,white = BB.COLOR_BLACK,BB.COLOR_WHITE
local function s(n) return max(1, Screen:scaleBySize(n)) end
local function clamp(x,a,b) return max(a,min(b,x)) end
local function inside(r,p)
    return r and p and p.x>=r.x and p.x<r.x+r.w and p.y>=r.y and p.y<r.y+r.h
end
local function note(msg) UI:show(Info:new{text=msg,timeout=1.4}) end
local function refresh() UI:setDirty("all","ui") end
local function label(bb,str,x,y,w,h,sz)
    local t=Text:new{text=str,face=Font:getFace("infofont",sz),max_width=w}
    local d=t:getSize()
    t:paintTo(bb,x+floor((w-d.w)/2),y+floor((h-d.h)/2))
    t:free()
end
local function box(bb,r)
    bb:paintRoundedRect(r.x,r.y,r.w,r.h,white,s(7))
    bb:paintBorder(r.x,r.y,r.w,r.h,s(1),black,s(7))
end
local function place(pos,w,h,dx,dy)
    local a,b=Screen:getWidth()-w,Screen:getHeight()-h
    return {x=floor(clamp(pos and pos.x*a or dx,0,a)),y=floor(clamp(pos and pos.y*b or dy,0,b)),w=w,h=h}
end
local function shifted(r,from,to)
    return {x=clamp((r.x+to.x-from.x)/max(1,Screen:getWidth()-r.w),0,1),
            y=clamp((r.y+to.y-from.y)/max(1,Screen:getHeight()-r.h),0,1)}
end
local function moved(a,b)
    return math.abs(a.x-b.x)+math.abs(a.y-b.y)>s(7)
end
local function drop(obj)
    if obj.image_widget then obj.image_widget:free(); obj.image_widget=nil end
end
local function ensure(dir)
    if lfs.attributes(dir,"mode")~="directory" then assert(lfs.mkdir(dir)) end
end
function Pins:here()
    local d=self.ui.document
    local p={page=self.ui:getCurrentPage()}
    if self.ui.rolling then p.xp=d:getXPointer() end
    return p
end
function Pins:page(p)
    if p.xp and self.ui.rolling then
        local ok,n=pcall(self.ui.document.getPageFromXPointer,self.ui.document,p.xp)
        if ok and n and n>0 then return n end
    end
    return p.page
end
function Pins:go(p)
    local ok=false
    if p.xp and self.ui.rolling then
        local valid,n=pcall(self.ui.document.getPageFromXPointer,self.ui.document,p.xp)
        if valid and n and n>0 then
            ok=pcall(function() self.ui:handleEvent(Event:new("GotoXPointer",p.xp)) end)
        end
    end
    if not ok then self.ui:handleEvent(Event:new("GotoPage",p.page)) end
    refresh()
end
function Pins:review(p)
    local origin = self:here()
    local pagemap = self.ui.pagemap
    if pagemap and pagemap:wantsPageLabels() then
        local page_label = pagemap:getCurrentPageLabel(true)
        if page_label ~= nil and page_label ~= "" then
            origin.label = tostring(page_label)
        end
    end
    self.state.back = origin
    self:go(p)
end
function Pins:resume()
    local dest = self.state.back
    if dest then
        self:go(dest)
        self.state.back = nil
        refresh()
    end
end
function Pins:geometry(viewer)
    local W,H=Screen:getWidth(),Screen:getHeight()
    local h=s(26)
    local w=s(42+8*#tostring(#self.state.items))
    local v=self.ui.view
    local footer=not viewer and v.footer_visible and v.footer and v.footer:getHeight() or 0
    local r=place(self.pos,w,h,W-w-s(7),H-footer-h-s(4))
    local arrow
    if self.state.back and not viewer then
        local back = self.state.back
        local page = back.label or tostring(back.page)
        local page_width = min(floor(W * 0.38), s(15 + 9 * #page))
        local gap = s(3)
        local width = page_width + h
        r.x = max(width + gap, r.x)
        arrow = { x = r.x - width - gap, y = r.y, w = width, h = h,
                  page = page, page_width = page_width }
    end
    return r,arrow
end
function Pins:paint(bb,viewer)
    if not self.active or self.hidden then return end
    local r,a=self:geometry(viewer)
    local start=a and a.x or r.x
    local width=r.x+r.w-start
    if self.patch and (self.patch:getWidth()~=width or self.patch:getHeight()~=r.h) then
        self.patch:free(); self.patch=nil
    end
    self.patch=self.patch or BB.new(width,r.h,BB.TYPE_BB8)
    self.patch:blitFrom(bb,0,0,start,r.y,width,r.h)
    self.patch_x,self.patch_y=start,r.y
    if a then
        box(bb,a)
        local inset = s(3)
        label(bb, a.page, a.x + inset, a.y, a.page_width - inset, a.h, 16)
        local x = a.x + a.page_width + floor(a.h / 2)
        local y = a.y + floor(a.h / 2)
        bb:paintRect(x-s(6),y-s(1),s(13),s(2),black)
        for i=0,s(6) do
            bb:paintRect(x-s(7)+i,y-i,s(2),s(2),black)
            bb:paintRect(x-s(7)+i,y+i,s(2),s(2),black)
        end
    end
    box(bb,r)
    local x,y=r.x+s(14),r.y+s(4)
    bb:paintRoundedRect(x-s(6),y,s(12),s(3),black,s(1))
    bb:paintRect(x-s(4),y+s(2),s(8),s(7),black)
    for i=0,s(3) do bb:paintRect(x-s(4)-i,y+s(8)+i,s(8)+2*i,1,black) end
    bb:paintRect(x-s(1),y+s(11),s(2),s(6),black)
    bb:paintRect(x,y+s(17),1,s(2),black)
    label(bb,tostring(#self.state.items),r.x+s(25),r.y,r.w-s(29),r.h,16)
end
function Pins:draw(bb,viewer)
    local ok,err=pcall(self.paint,self,bb,viewer)
    if not ok then log.warn("FloatingPins paint",err) end
end
-- PluginLoader stores the install directory in self.path.
local function completePNG(file)
    local f=io.open(file,"rb")
    if not f then return false end
    local head=f:read(8)
    local tail=f:seek("end",-12) and f:read(12)
    f:close()
    return head=="\137PNG\r\n\26\n" and tail=="\0\0\0\0IEND\174\66\96\130"
end
function Pins:pinFilePath(p)
    if p.file and p.file:match("^%d+_%d+%.png$") then return self.dir.."/"..p.file end
end
function Pins:capture(viewer)
    local p=self:here()
    p.kind=viewer and "插图" or "页面"
    local list=self.state.items
    for i,item in ipairs(list) do
        if not viewer and item.kind==p.kind and ((p.xp and item.xp==p.xp) or (not p.xp and item.page==p.page)) and self:pinFilePath(item) and lfs.attributes(self:pinFilePath(item),"size") then
            self.index=i
            note("本页已固定 · 第 "..i.." 枚图钉")
            return
        end
    end
    ensure(self.root); ensure(self.dir)
    local id=os.time()
    local i=0
    repeat
        i=i+1
        p.file=id.."_"..i..".png"
    until not lfs.attributes(self:pinFilePath(p))
    local dest=self:pinFilePath(p)
    local img=viewer and viewer.image
    local copy
    local ok,err=pcall(function()
        -- Avoid making a second giant original bitmap on low-memory readers.
        if img and img.getWidth and img:getWidth()*img:getHeight()<=Screen:getWidth()*Screen:getHeight()*2 then
            img:writePNG(dest..".part")
        else
            copy=BB.new(Screen:getWidth(),Screen:getHeight(),BB.TYPE_BB8)
            copy:blitFrom(Screen.bb)
            if self.patch then copy:blitFrom(self.patch,self.patch_x,self.patch_y) end
            copy:writePNG(dest..".part")
        end
        assert(completePNG(dest..".part"),"incomplete PNG")
        assert(os.rename(dest..".part",dest))
    end)
    if copy then copy:free() end
    if not ok then
        os.remove(dest..".part")
        log.warn("FloatingPins capture",err)
        note("保存失败，请检查存储空间")
        return
    end
    table.insert(list,p)
    local saved,dir=pcall(function()
        self.ui.doc_settings:saveSetting("floatingpins_v1",self.state)
        return self.ui.doc_settings:flush(nil,true)
    end)
    if not saved or not dir then
        table.remove(list)
        os.remove(dest)
        note("图钉索引保存失败，请检查可用空间")
        return
    end
    self.index=#list
    refresh()
    note("图钉保存成功")
end
function Pins:open(viewer)
    local list=self.state.items
    if #list==0 then note("长按图钉保存当前页或放大的插图"); return end
    if self.gallery then return end
    local g=Gallery:new{owner=self,viewer=viewer,index=clamp(self.index or #list,1,#list)}
    self.gallery=g
    UI:show(g)
end
function Pins:gesture(g,viewer)
    if not self.active or self.hidden or not g or not g.pos or self.gallery then return end
    local t,p=g.ges,g.pos
    local r,a=self:geometry(viewer)
    if t=="hold" then
        self.holding=nil
        if inside(r,p) or inside(a,p) then
            self.holding={x=p.x,y=p.y,arrow=inside(a,p),viewer=viewer}
            return true
        end
    elseif t=="hold_pan" and self.holding then return true
    elseif t=="hold_release" and self.holding then
        local from=self.holding
        self.holding=nil
        if from.viewer~=viewer then return true end
        if moved(from,p) then
            self.pos=shifted(r,from,p)
            G_reader_settings:saveSetting("floatingpins_position",self.pos)
            refresh()
        elseif from.arrow then self:resume()
        else self:capture(viewer) end
        return true
    elseif t=="tap" then
        self.holding=nil
        if inside(a,p) then self:resume(); return true end
        if inside(r,p) then self:open(viewer); return true end
    elseif t=="touch" then self.holding=nil end
end
function Pins:intercept(widget,viewer)
    local old=widget.handleEvent
    local fn=function(w,e,...)
        if self.active and e.handler=="onGesture" and not Input._onGesture then
            local ok,used=pcall(self.gesture,self,e.args[1],viewer)
            if not ok then log.warn("FloatingPins gesture",used); note("图钉操作失败"); return true end
            if used then return true end
        end
        return old(w,e,...)
    end
    widget.handleEvent=fn
    if not viewer then self.original,self.handler=old,fn end
end
function Gallery:layout()
    local W,H=Screen:getWidth(),Screen:getHeight()
    local w,h=floor(W*.83),floor(H*.79)
    if self.large then w,h=W,H end
    self.r=place(not self.large and self.owner.state.panel or nil,w,h,(W-w)/2,(H-h)/2)
    local r=self.r
    local bar=s(35)
    self.header={x=r.x,y=r.y,w=w,h=bar}
    self.closebtn={x=r.x+w-s(54),y=r.y,w=s(54),h=bar}
    self.body={x=r.x+s(6),y=r.y+bar,w=w-s(12),h=h-2*bar}
    self.bottom={x=r.x,y=r.y+h-bar,w=w,h=bar}
    self.dimen=Geom:new{x=r.x,y=r.y,w=w,h=h}
end
function Gallery:init()
    self:layout()
end
function Gallery:paintTo(bb)
    if not self.owner.active then return end
    local o=self.owner
    local item=o.state.items[self.index]
    if not item then return end
    local r,b,foot=self.r,self.body,self.bottom
    box(bb,r)
    local title=item.kind.."  ·  第 "..o:page(item).." 页     "..self.index.." / "..#o.state.items
    label(bb,title,r.x+s(5),r.y,r.w-s(63),self.header.h,16)
    label(bb,"关闭",self.closebtn.x,r.y,self.closebtn.w,self.header.h,15)
    bb:paintRect(b.x,b.y-1,b.w,1,black)
    bb:paintRect(b.x,b.y+b.h,b.w,1,black)
    local path=o:pinFilePath(item)
    local ok=path and lfs.attributes(path,"size") and pcall(function()
        self.image_widget=self.image_widget or Image:new{file=path,width=b.w,height=b.h,scale_factor=0,file_do_cache=false}
        self.image_widget:paintTo(bb,b.x,b.y)
    end)
    if not ok then label(bb,"预览不可用，长按仍可跳转",b.x,b.y,b.w,b.h,16) end
    local step=floor(foot.w/4)
    for i,text in ipairs({"上一张",self.large and "缩小" or "放大","下一张","移除"}) do
        label(bb,text,foot.x+step*(i-1),foot.y,step,foot.h,15)
    end
end
function Gallery:turn(delta)
    self.index=(self.index-1+delta)%#self.owner.state.items+1
    self.owner.index=self.index
    drop(self); refresh()
end
function Gallery:zoom()
    self.large=not self.large
    drop(self); self:layout(); refresh()
end
function Gallery:onCloseWidget()
    drop(self)
    self.owner.gallery=nil
    refresh()
end
function Gallery:onBack()
    UI:close(self)
    return true
end
function Gallery:removePin()
    local o=self.owner
    local list=o.state.items
    local item=list[self.index]
    UI:show(Confirm:new{text="移除这枚图钉？原书不会改变。",ok_text="移除",ok_callback=function()
        if not o.active or list[self.index]~=item then return end
        drop(self)
        table.remove(list,self.index)
        o.ui.doc_settings:saveSetting("floatingpins_v1",o.state)
        if not o.ui.doc_settings:flush(nil,true) then
            table.insert(list,self.index,item)
            note("移除失败，已保留图钉")
            return
        end
        local path=o:pinFilePath(item)
        if path then os.remove(path) end
        if #list==0 then self:onBack() else self:turn(0) end
    end})
end
function Gallery:onGesture(g)
    local t,p=g.ges,g.pos
    if not p then return true end
    if t=="tap" then
        if not inside(self.r,p) or inside(self.closebtn,p) then self:onBack()
        elseif inside(self.body,p) then self:zoom()
        elseif inside(self.bottom,p) then
            local n=floor((p.x-self.bottom.x)/floor(self.bottom.w/4))
            if n==0 then self:turn(-1) elseif n==1 then self:zoom()
            elseif n==2 then self:turn(1) else self:removePin() end
        end
    elseif t=="swipe" then
        if g.direction=="west" then self:turn(1) elseif g.direction=="east" then self:turn(-1) end
    elseif t=="hold" then
        self.start={x=p.x,y=p.y}
    elseif t=="hold_release" and self.start then
        local from=self.start
        self.start=nil
        if moved(from,p) and not self.large then
            self.owner.state.panel=shifted(self.r,from,p)
            self:layout(); refresh()
        elseif not moved(from,p) and inside(self.body,from) then
            local item=self.owner.state.items[self.index]
            self:onBack()
            if self.viewer then UI:close(self.viewer) end
            self.owner:review(item)
        end
    end
    return true
end
function Gallery:onSetDimensions()
    drop(self); self:layout()
end
function Pins:init()
    if self.ui and self.ui.menu then self.ui.menu:registerToMainMenu(self) end
end
function Pins:addToMainMenu(menu)
    menu.floatingpins={
        text="悬浮图钉",
        sub_item_table={
            {text="显示悬浮按钮",checked_func=function() return not self.hidden end,
             callback=function()
                self.hidden=not self.hidden
                G_reader_settings:saveSetting("floatingpins_hidden",self.hidden)
                refresh()
             end},
            {text="查看本书图钉",callback=function(menu)
                if menu and menu.closeMenu then menu:closeMenu() end
                UI:nextTick(function() if self.active then self:open() end end)
             end},
            {text="复位按钮和预览窗",callback=function()
                self.pos=nil
                self.state.panel=nil
                G_reader_settings:delSetting("floatingpins_position")
                refresh()
             end},
            {text="操作说明",callback=function()
                UI:show(Info:new{text="长按图钉，松手固定页面或插图。按住拖动可调整位置。\n\n轻点图钉查看，左右滑动切换，点图放大，长按图跳回原页。\n\n箭头左侧显示本次跳转前的页码。点箭头返回该页。"})
             end},
        },
    }
end
function Pins:onReaderReady()
    if self.active or not self.ui.document then return end
    local ds=self.ui.doc_settings
    self.state=ds:readSetting("floatingpins_v1") or {items={}}
    self.root=Data:getDataDir().."/floatingpins"
    local id=ds:readSetting("partial_md5_checksum")
    if not self.state.id or not tostring(self.state.id):match("^%w+$") then
        self.state.id=(type(id)=="string" and id:match("^%x+$")) or (tostring(os.time())..tostring(math.random(100000,999999)))
    end
    self.dir=self.root.."/"..self.state.id
    ds:saveSetting("floatingpins_v1",self.state)
    self.pos=G_reader_settings:readSetting("floatingpins_position")
    self.hidden=G_reader_settings:isTrue("floatingpins_hidden")
    self.active=true
    self.ui.view:registerViewModule("floatingpins",{paintTo=function(_,bb) self:draw(bb) end})
    self:intercept(self.ui)
    local init=Viewer.init
    self.viewer_init=init
    self.viewer_hook=function(v,...)
        init(v,...)
        if self.active and v.fullscreen and v.image and not v.with_title_bar then
            local paint=v.paintTo
            v.paintTo=function(w,bb,x,y)
                paint(w,bb,x,y)
                self:draw(bb,w)
            end
            self:intercept(v,v)
        end
    end
    Viewer.init=self.viewer_hook
end
function Pins:onCloseDocument()
    if not self.active then return end
    self.active=false
    if self.gallery then UI:close(self.gallery) end
    if self.ui.handleEvent==self.handler then self.ui.handleEvent=self.original end
    if Viewer.init==self.viewer_hook then Viewer.init=self.viewer_init end
    self.ui.view.view_modules.floatingpins=nil
    if self.patch then self.patch:free(); self.patch=nil end
    self.holding=nil
end
return Pins

