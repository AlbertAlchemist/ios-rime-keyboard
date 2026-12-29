-- 英文状态下整段输入标记为 en_word，不进入拼音翻译器
return function(segmentation, env)
    if not env.engine.context:get_option("ascii_mode") then return true end
    local s, e = segmentation:get_current_start_position(), #segmentation.input
    if s < e then
        local seg = Segment(s, e)
        seg.tags = Set({ "en_word" })
        segmentation:add_segment(seg)
    end
    return false
end
