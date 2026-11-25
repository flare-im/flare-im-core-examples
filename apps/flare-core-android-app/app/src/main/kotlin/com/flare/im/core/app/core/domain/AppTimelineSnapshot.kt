package com.flare.im.core.app.core.domain

data class AppTimelineSnapshot(
    val conversation: AppConversation?,
    val messages: List<AppMessage>,
    val hasMore: Boolean,
)
