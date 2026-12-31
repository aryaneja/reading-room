-- Only synthetic, local data. The fake client never receives account details.
local groups = {
    {"Daily", "The City Desk", "Morning Edition", "The Observer's Post", "Weekend Review"},
    {"Technology", "New Machines", "The Circuit", "Open Systems", "Digital Press"},
    {"Culture", "The Gallery", "Book Notes", "Sunday Cinema", "The Listening Room"},
    {"Science", "Field Journal", "Night Sky", "Atlas", "The Naturalist"},
    {"Travel", "Waypoints", "Long Distance", "Elsewhere", "On Foot"},
}
local subjects = {
    {"The return of the night train", "A sleeper service is quietly changing how two cities see each other."},
    {"What makes a library feel like a living room?", "Inside the reading rooms where visitors are encouraged to stay all day."},
    {"The hands that keep the city clocks in time", "A small workshop still makes brass gears for the clock above the station."},
    {"A second life for the old freight depot", "The platforms are now home to a kitchen, a print shop and a cinema."},
    {"A field guide to the sounds of the city at dawn", "A sound artist shares her favourite places to listen before the day begins."},
    {"The curious economics of a corner shop", "One family has watched the neighbourhood change for forty years."},
    {"Where the river goes when it disappears underground", "A group of walkers has mapped a network of forgotten streams."},
    {"Dispatches from the last independent map shop", "For some travellers, the journey still starts on paper."},
    {"Under the arches, a garden grows", "Volunteers have turned an abandoned railway cutting into a meadow."},
    {"In praise of a very slow walk", "What happens when you leave the phone and the route at home?"},
    {"How to move a museum", "Inside the meticulous work of transporting fragile objects across town."},
    {"The street that went dark for a night", "One neighbourhood switched off its lights to see the stars."},
    {"A new address for a hundred old trees", "An unusual rescue project is taking shape to the west of the city."},
    {"The everyday art of repairing things", "An open workshop brings neighbours and their broken appliances together."},
    {"Why the oldest bridge still moves", "A dawn visit to the engineers who operate a Victorian landmark."},
}
local authors={"Leah West","Tom Reed","Mira Lane","Ari Bell","Theo James","Anna Ford","Kit Hall"}
local train=[[
<p>At ten minutes to eleven, the departure board flickers and everyone on the concourse looks up. There is only one train left. Its destination is a city that will be waking up just as we arrive.</p>
<p>On board, the conductor has made up the bunks. There is a small reading lamp above each pillow and a <a href="https://rail.example/timetable">paper timetable</a> tucked into the window frame.</p>]]
local photo='<figure><img src="https://example.invalid/rail.svg"><figcaption>The railway through the valley, drawn for this sample issue.</figcaption></figure>'
local video='<iframe title="Across the valley by night train" src="https://www.youtube-nocookie.com/embed/TrainDemo01"></iframe>'
local timetable=[[
<table><caption>Overnight service</caption>
<thead><tr><th>Station</th><th>Arrives</th><th>Departs</th></tr></thead>
<tbody><tr><td>Central</td><td>—</td><td>22:55</td></tr>
<tr><td>Border Junction</td><td>06:08</td><td>06:15</td></tr>
<tr><td>Harbour</td><td>08:05</td><td>—</td></tr></tbody></table>]]
local continuation=[[
<h2>After the last departure</h2>
<p>Our carriage slips past the backs of houses. A kitchen light, a blue television, a row of allotments. At the edge of town the windows become mirrors.</p>
<p>For years the overnight route existed only in the memories of the people who ran it. When the service returned, even the old station cafe began to open late again. On Fridays it stays busy until midnight.</p>
<blockquote>“The best part is waking up somewhere else and having the whole day ahead of you.”</blockquote>
<p>The line follows the river for much of the night. In the old days the engines stopped twice for water, and a village grew up around each stop. Today the only sign of the first village is a little patch of orange light in the valley.</p>
<h2>Breakfast at the border</h2>
<p>At six there is a quiet knock. Coffee comes in a china cup, strong enough to survive a generous pour of milk. We eat warm rolls and watch the mountains come into focus.</p>
<p>The train is still an hour from its destination when the first commuters appear on the platforms. A child waves at our window. In the corridor, the conductor folds up the spare blankets and checks the timetable one last time.</p>
<p>We pull in just after eight. At the end of the platform a florist is unpacking buckets of flowers. The morning has barely begun.</p>]]
local client={BASE_URL="https://example.invalid", read={}, originals={}}
local function key(id,n) return tostring(id)..":"..n end
-- Include quiet publishers, a completely read folder, and one last unread.
for id,count in ipairs({15,7,0,1,6,12,0,4,0,0,0,0,5,13,8,0,6,4,14,7}) do
    for i=count+1,#subjects do client.read[key(id,i)]=true end
end
function client:buildTree()
    local tree={children={}}
    local id=0
    for _,group in ipairs(groups) do
        local folder={kind="folder",title=group[1],children={}}
        for j=2,#group do
            id=id+1
            local count=0
            for n=1,#subjects do
                if not self.read[key(id,n)] then count=count+1 end
            end
            table.insert(folder.children,{kind="feed",title=group[j],id=tostring(id),feed={nt=count}})
        end
        table.insert(tree.children,folder)
    end
    return true,tree
end
function client:fetchStories(feed,opts)
    local list={}
    local id=tonumber(feed)
    local limit=id and #subjects or 20*#subjects
    local skipped=(opts.page-1)*10
    for i=1,limit do
        local source=id or (i-1)%20+1
        local n=id and i or math.ceil(i/20)
        if opts.oldest then n=#subjects-n+1 end
        local hash=key(source,n)
        local include=(not opts.publishers or opts.publishers[tostring(source)]) and
            (opts.read_filter=="all" or not self.read[hash])
        if include and skipped>0 then
            skipped=skipped-1
        elseif include and #list==10 then
            return true,{stories=list,more_stories=true}
        elseif include then
            local ix=(n-1+(source-1)*4)%#subjects+1
            local subject=subjects[ix]
            local body=ix==1 and train or "<p>"..subject[2].."</p>"
            if ix==1 then body=body..video..timetable
            elseif ix%3==1 then body=body..photo end
            self.originals[hash]=body..(ix==1 and "" or "<p>From our sample issue on overnight travel.</p>"..train)..continuation
            table.insert(list,{story_feed_id=tostring(source),story_title=subject[1],story_content=body,
                story_hash=hash,author=authors[(ix-1)%#authors+1],timestamp=os.time()-i*i*420,
                read=self.read[hash],permalink="https://example.invalid/"..hash})
        end
    end
    return true,{stories=list,more_stories=false}
end
function client:authorizedRequest(opts)
    local hash=opts.url:match("story_hash=(.+)$")
    return true,{original_text=self.originals[hash]}
end
function client:markFeedAsRead(id)
    for i=1,#subjects do self.read[key(id,i)]=true end
    return true,{}
end
function client:markStoryAsUnread(_,story)
    self.read[story.story_hash]=false
    return true,{}
end
function client:markStoryAsRead(_,story)
    self.read[story.story_hash]=true
    return true,{}
end
-- Reuse the sample issue for saved articles. No account or network access.
local saved={archived={[14]=true,[15]=true},deleted={},stars={[2]=true,[5]=true,[10]=true},progress={[2]=.34,[4]=.68}}
client.instapaper=saved
function saved:apiAddBookmark(params)
    table.insert(subjects,{"Saved article",params.url})
    return true
end
function saved:isLoggedIn() return true end
function saved:usesV2() return true end
function saved:apiListFolders()
    return {{text="Long reads",value="long"},{text="Travel",value="travel"},{text="Design",value="design"}}
end
function saved:apiListBookmarks(folder,limit,offset)
    local domains={"waypoints.example","booknotes.example","thecitydesk.example","atlas.example"}
    local list={}
    for i,subject in ipairs(subjects) do
        if not self.deleted[i] and ((folder=="unread" and not self.archived[i]) or (folder=="starred" and self.stars[i])
            or (folder=="archive" and self.archived[i]) or (folder=="long" and i%2==0)
            or (folder=="travel" and (i==1 or i==8 or i==10)) or (folder=="design" and i%3==0)) then
            table.insert(list,{bookmark_id=i,word_count=240+170*i,title=subject[1],description=subject[2],progress=self.progress[i],
                author=authors[(i-1)%#authors+1],url="https://"..domains[(i-1)%#domains+1].."/"..i,
                time=os.time()-i*i*870,starred=self.stars[i] and "1" or "0"})
        end
    end
    local items={}
    for i=offset+1,math.min(#list,offset+limit) do table.insert(items,list[i]) end
    return true,items,#items,#list
end
function saved:apiGetArticleHtml(b)
    local body=b.bookmark_id==1 and train..photo..timetable or "<p>"..b.description.."</p>"
    return "<html><head><title>Sample</title></head><body>"..body..continuation.."</body></html>"
end
function saved:apiBookmarkAction(action,id)
    if action=="archive" then self.archived[id]=true
    elseif action=="delete" then self.deleted[id]=true
    elseif action=="star" then self.stars[id]=true
    else return false end
    return true
end
function saved:queueReadingProgress(id,value) self.progress[id]=value end
return client
