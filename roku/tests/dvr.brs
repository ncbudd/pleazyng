' brs -r roku/tests roku/components/{PleazyngScene,Dvr}.brs roku/tests/dvr.brs
sub Main()
    row = {Id:"p", Name:"News", ChannelId:"c", StartDate:"2027-01-02T14:00:00Z"}
    plan = {ProgramId:"p", ChannelId:"c", StartDate:"2027-01-02T14:00:00.0000000Z", EndDate:"2027-01-02T14:30:00Z"}
    if not DvrMatches(row, plan) then FailDvr("matching program")
    plan.ChannelId = "wrong"
    if DvrMatches(row, plan) then FailDvr("channel")
    plan.ChannelId = "c"
    plan.EndDate = plan.StartDate
    if DvrMatches(row, plan) then FailDvr("end time")
    if DvrMatches(row, invalid) then FailDvr("missing plan")
    items = [invalid, {}, row, "bad"]
    page = DvrPage({Items:items, TotalRecordCount:82}, false, 40)
    if page.Count() <> 4 or page[0].offset <> 0 or page[1].action <> "dvrReview" or page[2].offset <> 80 then FailDvr("guide")
    row.TimerId = "t"
    if DvrItem(row, false).action <> "dvrScheduled" then FailDvr("duplicate")
    for i = 4 to 40
        items.Push(row)
    end for
    page = DvrPage({Items:items}, true, 40)
    if page.Count() <> 3 or page[1].program.Id <> "p" or page[1].action <> "dvrReview" then FailDvr("timers")
    row.Id = "../unsafe"
    if DvrItem(row, true) <> invalid then FailDvr("timer id")
    if DvrPage({Items:{}}, false, 0) <> invalid then FailDvr("invalid schedule")
    print "Roku guide, timer, pagination and mismatch checks passed"
end sub

sub FailDvr(reason as string)
    print reason
    bad = invalid
    bad.fail()
end sub
