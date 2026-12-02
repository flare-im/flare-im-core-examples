import 'package:flare_core_flutter_app/shared/i18n/flare_locale.dart';

part 'flare_messages_en_us.dart';
part 'flare_messages_zh_cn.dart';

/// 与 Vue `flareMessages` 核心键对齐的文案树（登录 / 会话 / 聊天 / 连接 / 设置）。
final class FlareMessages {
  const FlareMessages._(this.locale, this._root);

  final FlareLocale locale;
  final Map<String, dynamic> _root;

  factory FlareMessages.of(FlareLocale locale) {
    return FlareMessages._(
      locale,
      _catalog[locale] ?? _catalog[FlareLocale.zhCn]!,
    );
  }

  String t(String path) {
    final parts = path.split('.');
    Object? node = _root;
    for (final part in parts) {
      if (node is! Map) return path;
      node = node[part];
    }
    if (node is String) return node;
    return path;
  }

  FlareNavCopy get nav => FlareNavCopy(this);
  FlareLoginCopy get login => FlareLoginCopy(this);
  FlareConversationCopy get conversation => FlareConversationCopy(this);
  FlareChatCopy get chat => FlareChatCopy(this);
  FlareComposerCopy get composer => FlareComposerCopy(this);
  FlareConnectionCopy get connection => FlareConnectionCopy(this);
  FlareSettingsCopy get settings => FlareSettingsCopy(this);
  FlareSdkLabCopy get sdkLab => FlareSdkLabCopy(this);
  FlareSearchCopy get search => FlareSearchCopy(this);
  FlareDetailsCopy get details => FlareDetailsCopy(this);
}

final class FlareNavCopy {
  const FlareNavCopy(this._m);
  final FlareMessages _m;
  String get login => _m.t('nav.login');
  String get conversations => _m.t('nav.conversations');
  String get sdkLab => _m.t('nav.sdkLab');
  String get settings => _m.t('nav.settings');
}

final class FlareLoginCopy {
  const FlareLoginCopy(this._m);
  final FlareMessages _m;
  String get brandTitle => _m.t('login.brandTitle');
  String get brandSubtitle => _m.t('login.brandSubtitle');
  String get brandHeadline => _m.t('login.brandHeadline');
  String get brandDescription => _m.t('login.brandDescription');
  String get welcomeTitle => _m.t('login.welcomeTitle');
  String get welcomeSubtitle => _m.t('login.welcomeHint');
  String get welcomeHint => _m.t('login.welcomeHint');
  String get userIdLabel => _m.t('login.userIdLabel');
  String get userIdPlaceholder => _m.t('login.userIdPlaceholder');
  String get loginButton => _m.t('login.loginButton');
  String get userIdHint => _m.t('login.userIdHint');
  String get userIdRequired => _m.t('login.userIdRequired');
  String get footerPrimary => _m.t('login.footerPrimary');
  String get footerSecondary => _m.t('login.footerSecondary');
  String get cancel => _m.t('login.cancel');
  String get connected => _m.t('login.connected');
  String get disconnected => _m.t('login.disconnected');
  String get stagePreparing => _m.t('login.stagePreparing');
  String get stageInitializing => _m.t('login.stageInitializing');
  String get stageConnecting => _m.t('login.stageConnecting');
  String get tokenRejected => _m.t('login.tokenRejected');
}

final class FlareConversationCopy {
  const FlareConversationCopy(this._m);
  final FlareMessages _m;
  String get title => _m.t('conversation.title');
  String get searchPlaceholder => _m.t('conversation.searchPlaceholder');
  String get pinnedSection => _m.t('conversation.pinnedSection');
  String get allSection => _m.t('conversation.allSection');
  String get emptyTitle => _m.t('conversation.emptyTitle');
  String get emptyHint => _m.t('conversation.emptyHint');
  String get startChat => _m.t('conversation.startChat');
  String get emptySearchTitle => _m.t('conversation.emptySearchTitle');
  String get emptySearchHint => _m.t('conversation.emptySearchHint');
  String get filterAll => _m.t('conversation.filterAll');
  String get filterUnread => _m.t('conversation.filterUnread');
  String get filterMention => _m.t('conversation.filterMention');
  String get filterPinned => _m.t('conversation.filterPinned');
  String get filterMuted => _m.t('conversation.filterMuted');
  String get filterArchived => _m.t('conversation.filterArchived');
  String get filterDraft => _m.t('conversation.filterDraft');
  String get draftPrefix => _m.t('conversation.draftPrefix');
  String get noMessagePreview => _m.t('conversation.noMessagePreview');
  String get previewSticker => _m.t('conversation.previewSticker');
  String get previewEmoji => _m.t('conversation.previewEmoji');
  String get currentAccount => _m.t('conversation.currentAccount');
  String get sdkLabSubtitle => _m.t('conversation.sdkLabSubtitle');
  String get language => _m.t('conversation.language');
  String get languageZh => _m.t('conversation.languageZh');
  String get languageEn => _m.t('conversation.languageEn');
}

final class FlareChatCopy {
  const FlareChatCopy(this._m);
  final FlareMessages _m;

  String _fmt(String path, Map<String, Object?> args) {
    var s = _m.t(path);
    args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
    return s;
  }

  // 连接 / 输入态
  String composerPlaceholder(String name) =>
      _fmt('chat.composerPlaceholder', {'name': name});
  String get send => _m.t('chat.send');
  String get typing => _m.t('chat.typing');
  String get connectionStable => _m.t('chat.connectionStable');
  String get connectionConnecting => _m.t('chat.connectionConnecting');
  String get connectionDisconnected => _m.t('chat.connectionDisconnected');
  String get searchMessages => _m.t('chat.searchMessages');
  String get syncConversation => _m.t('chat.syncConversation');
  String get pullFromServer => _m.t('chat.pullFromServer');
  String get conversationDetails => _m.t('chat.conversationDetails');
  String get multiSelectCount => _m.t('chat.multiSelectCount');
  String get selectTitle => _m.t('chat.selectTitle');
  String get selectHint => _m.t('chat.selectHint');
  String multiSelectCountOf(int count) =>
      _fmt('chat.multiSelectCount', {'count': count});
  String get peerTyping => _m.t('chat.peerTyping');
  String typingMany(int count) => _fmt('chat.typingMany', {'count': count});
  String get online => _m.t('chat.online');
  String get offline => _m.t('chat.offline');
  String get chatTitle => _m.t('chat.chatTitle');
  String get defaultUserName => _m.t('chat.defaultUserName');

  // 消息类型短标签
  String get typeText => _m.t('chat.typeText');
  String get typeImage => _m.t('chat.typeImage');
  String get typeVideo => _m.t('chat.typeVideo');
  String get typeAudio => _m.t('chat.typeAudio');
  String get typeFile => _m.t('chat.typeFile');
  String get typeLocation => _m.t('chat.typeLocation');
  String get typeCard => _m.t('chat.typeCard');
  String get typeSticker => _m.t('chat.typeSticker');
  String get typeEmoji => _m.t('chat.typeEmoji');
  String get typeLink => _m.t('chat.typeLink');
  String get typeMiniProgram => _m.t('chat.typeMiniProgram');
  String get typeForward => _m.t('chat.typeForward');
  String get typeQuote => _m.t('chat.typeQuote');
  String get typeTopic => _m.t('chat.typeTopic');
  String get typeRichText => _m.t('chat.typeRichText');
  String get typeImageGroup => _m.t('chat.typeImageGroup');
  String get typeSystem => _m.t('chat.typeSystem');
  String get typeNotification => _m.t('chat.typeNotification');
  String get typeVote => _m.t('chat.typeVote');
  String get typeTask => _m.t('chat.typeTask');
  String get typeSchedule => _m.t('chat.typeSchedule');
  String get typeAnnouncement => _m.t('chat.typeAnnouncement');
  String get typeCustom => _m.t('chat.typeCustom');
  String get typePlaceholder => _m.t('chat.typePlaceholder');
  String get typeMessage => _m.t('chat.typeMessage');
  String typeUnknown(Object wire) => _fmt('chat.typeUnknown', {'wire': wire});

  // 业务状态
  String get statusUnknown => _m.t('chat.statusUnknown');
  String get statusTodo => _m.t('chat.statusTodo');
  String get statusPending => _m.t('chat.statusPending');
  String get statusInProgress => _m.t('chat.statusInProgress');
  String get statusDone => _m.t('chat.statusDone');
  String get statusClosed => _m.t('chat.statusClosed');
  String get statusCancelled => _m.t('chat.statusCancelled');

  // 送达 / 气泡
  String get sending => _m.t('chat.sending');
  String get read => _m.t('chat.read');
  String get resend => _m.t('chat.resend');
  String get resendUnsupported => _m.t('chat.resendUnsupported');
  String get recalled => _m.t('chat.recalled');
  String get recallExpired => _m.t('chat.recallExpired');
  String get recallWhileSending => _m.t('chat.recallWhileSending');
  String get forwardWhileSending => _m.t('chat.forwardWhileSending');
  String get markedImportant => _m.t('chat.markedImportant');
  String get copied => _m.t('chat.copied');
  String reactionFailed(Object e) => _fmt('chat.reactionFailed', {'e': e});
  String markFailed(Object e) => _fmt('chat.markFailed', {'e': e});

  // 长按菜单
  String get menuReply => _m.t('chat.menuReply');
  String get menuForward => _m.t('chat.menuForward');
  String get menuRecall => _m.t('chat.menuRecall');
  String get menuMultiSelect => _m.t('chat.menuMultiSelect');
  String get menuMark => _m.t('chat.menuMark');
  String get menuCopy => _m.t('chat.menuCopy');
  String get menuEdit => _m.t('chat.menuEdit');
  String get menuSave => _m.t('chat.menuSave');
  String get menuCollapse => _m.t('chat.menuCollapse');
  String get menuDelete => _m.t('chat.menuDelete');
  String get menuDeleteMessage => _m.t('chat.menuDeleteMessage');
  String get menuDeleteSelf => _m.t('chat.menuDeleteSelf');
  String get menuDeleteSelfHint => _m.t('chat.menuDeleteSelfHint');
  String get menuDeleteForAll => _m.t('chat.menuDeleteForAll');
  String get menuDeleteForAllHint => _m.t('chat.menuDeleteForAllHint');
  String get menuPinSelf => _m.t('chat.menuPinSelf');
  String get menuNoActions => _m.t('chat.menuNoActions');
  String get menuPickEmoji => _m.t('chat.menuPickEmoji');
  String get menuNoEmojiAssets => _m.t('chat.menuNoEmojiAssets');
  String get menuNothingToCopy => _m.t('chat.menuNothingToCopy');
  String get pinMessage => _m.t('chat.pinMessage');
  String get unpin => _m.t('chat.unpin');

  // 编辑 / 转发 / 撤回 (屏幕层动作)
  String get editMessage => _m.t('chat.editMessage');
  String get editRichText => _m.t('chat.editRichText');
  String get save => _m.t('chat.save');
  String get close => _m.t('chat.close');
  String get cancel => _m.t('chat.cancel');
  String get forwardSingle => _m.t('chat.forwardSingle');
  String get forwardMerged => _m.t('chat.forwardMerged');
  String forwardMergedCount(int count) =>
      _fmt('chat.forwardMergedCount', {'count': count});
  String forwardMergedTitle(int count) =>
      _fmt('chat.forwardMergedTitle', {'count': count});
  String get forwardMessage => _m.t('chat.forwardMessage');
  String get exitMultiSelect => _m.t('chat.exitMultiSelect');
  String get recallLatestSelf => _m.t('chat.recallLatestSelf');
  String get deleteSelfShort => _m.t('chat.deleteSelfShort');
  String get forwardedToCurrent => _m.t('chat.forwardedToCurrent');
  String get nothingToForward => _m.t('chat.nothingToForward');
  String get sdkMessageType => _m.t('chat.sdkMessageType');
  String get sdkMessageSent => _m.t('chat.sdkMessageSent');
  String get syncRequested => _m.t('chat.syncRequested');
  String forwardFailed(Object e) => _fmt('chat.forwardFailed', {'e': e});
  String deleteFailed(Object e) => _fmt('chat.deleteFailed', {'e': e});
  String sendFailed(Object e) => _fmt('chat.sendFailed', {'e': e});
  String richTextSendFailed(Object e) =>
      _fmt('chat.richTextSendFailed', {'e': e});
  String richTextEditFailed(Object e) =>
      _fmt('chat.richTextEditFailed', {'e': e});
  String quoteSendFailed(Object e) => _fmt('chat.quoteSendFailed', {'e': e});
  String get quoteFallbackPlain => _m.t('chat.quoteFallbackPlain');

  // 录音
  String get holdToRecord => _m.t('chat.holdToRecord');
  String get holdButtonToRecord => _m.t('chat.holdButtonToRecord');
  String get slideUpToCancel => _m.t('chat.slideUpToCancel');
  String get releaseToSend => _m.t('chat.releaseToSend');
  String get releaseToCancel => _m.t('chat.releaseToCancel');
  String get releaseToSendSlideCancel => _m.t('chat.releaseToSendSlideCancel');
  String get pickAudioFile => _m.t('chat.pickAudioFile');
  String get noMicPermission => _m.t('chat.noMicPermission');
  String get recordFailedRetry => _m.t('chat.recordFailedRetry');
  String recordFailed(Object msg) => _fmt('chat.recordFailed', {'msg': msg});
  String get recordPluginNotLoaded => _m.t('chat.recordPluginNotLoaded');

  // 下拉 / 空态
  String get pullToSync => _m.t('chat.pullToSync');
  String get noMessages => _m.t('chat.noMessages');

  // 名片 / 任务 / 日程 表单与卡片
  String get sendCard => _m.t('chat.sendCard');
  String get sendCardDesc => _m.t('chat.sendCardDesc');
  String get sendTask => _m.t('chat.sendTask');
  String get taskCardDesc => _m.t('chat.taskCardDesc');
  String get sendSchedule => _m.t('chat.sendSchedule');
  String get scheduleCardDesc => _m.t('chat.scheduleCardDesc');
  String get displayName => _m.t('chat.displayName');
  String get userId => _m.t('chat.userId');
  String get subtitleLabel => _m.t('chat.subtitleLabel');
  String get avatarUrlOptional => _m.t('chat.avatarUrlOptional');
  String get taskTitleLabel => _m.t('chat.taskTitleLabel');
  String get taskTitleDefault => _m.t('chat.taskTitleDefault');
  String get participantIds => _m.t('chat.participantIds');
  String get commaOrSpaceSeparated => _m.t('chat.commaOrSpaceSeparated');
  String get statusLabel => _m.t('chat.statusLabel');
  String get scheduleTitleLabel => _m.t('chat.scheduleTitleLabel');
  String get scheduleTitleDefault => _m.t('chat.scheduleTitleDefault');
  String get minutesUntilStart => _m.t('chat.minutesUntilStart');
  String get durationMinutes => _m.t('chat.durationMinutes');
  String get latitude => _m.t('chat.latitude');
  String get longitude => _m.t('chat.longitude');
  String mustBeNumber(String label) =>
      _fmt('chat.mustBeNumber', {'label': label});
  String get atLeastOneImageRow => _m.t('chat.atLeastOneImageRow');
  String get voteMinOptions => _m.t('chat.voteMinOptions');

  // 图片 / 图组
  String get originalImage => _m.t('chat.originalImage');
  String originalImageBytes(Object s) =>
      _fmt('chat.originalImageBytes', {'s': s});
  String originalImageKb(Object s) => _fmt('chat.originalImageKb', {'s': s});
  String originalImageMb(Object s) => _fmt('chat.originalImageMb', {'s': s});
  String get imageLoadFailed => _m.t('chat.imageLoadFailed');
  String get cannotShowLocalImage => _m.t('chat.cannotShowLocalImage');
  String get photos => _m.t('chat.photos');
  String photosCount(int total) => _fmt('chat.photosCount', {'total': total});

  // 投票
  String get joinVote => _m.t('chat.joinVote');
  String get startVote => _m.t('chat.startVote');
  String get voteNoId => _m.t('chat.voteNoId');
  String get voteInAppHint => _m.t('chat.voteInAppHint');
  String voteParticipants(int count) =>
      _fmt('chat.voteParticipants', {'count': count});
  String voteOptionsHint(int count) =>
      _fmt('chat.voteOptionsHint', {'count': count});
  String voteParticipantLine(String value) =>
      _fmt('chat.voteParticipantLine', {'value': value});

  // 日程
  String get businessParams => _m.t('chat.businessParams');
  String get meeting => _m.t('chat.meeting');
  String get meetingLink => _m.t('chat.meetingLink');
  String get participationStatus => _m.t('chat.participationStatus');
  String get scheduleReminder => _m.t('chat.scheduleReminder');
  String get viewSchedule => _m.t('chat.viewSchedule');
  String get communicationMeeting => _m.t('chat.communicationMeeting');
  String schedulePrefix(String value) =>
      _fmt('chat.schedulePrefix', {'value': value});
  String scheduleParticipants(String value) =>
      _fmt('chat.scheduleParticipants', {'value': value});

  // 任务
  String get assignTask => _m.t('chat.assignTask');
  String get deadline => _m.t('chat.deadline');
  String get assign => _m.t('chat.assign');
  String get viewTask => _m.t('chat.viewTask');
  String taskPrefix(String value) => _fmt('chat.taskPrefix', {'value': value});
  String deadlinePrefix(String value) =>
      _fmt('chat.deadlinePrefix', {'value': value});
  String assignedTo(String value) => _fmt('chat.assignedTo', {'value': value});

  // 转发详情
  String get noForwardContent => _m.t('chat.noForwardContent');
  String get unknownSender => _m.t('chat.unknownSender');
  String get tapForDetails => _m.t('chat.tapForDetails');
  String get chatHistory => _m.t('chat.chatHistory');
  String get remark => _m.t('chat.remark');
  String remarkPrefix(String value) =>
      _fmt('chat.remarkPrefix', {'value': value});
  String forwardTotalMessages(int total) =>
      _fmt('chat.forwardTotalMessages', {'total': total});
  String forwardMore(int more) => _fmt('chat.forwardMore', {'more': more});

  // 公告 / 通知 / 小程序 / 位置 / 链接 / 文件
  String get groupAnnouncement => _m.t('chat.groupAnnouncement');
  String get publishedByOwner => _m.t('chat.publishedByOwner');
  String get viewDetails => _m.t('chat.viewDetails');
  String announcementA11y(String value) =>
      _fmt('chat.announcementA11y', {'value': value});
  String get systemNotification => _m.t('chat.systemNotification');
  String get miniProgramWip => _m.t('chat.miniProgramWip');
  String miniProgramWipId(Object id) =>
      _fmt('chat.miniProgramWipId', {'id': id});
  String get tapToOpenMiniProgram => _m.t('chat.tapToOpenMiniProgram');
  String get cannotOpenMap => _m.t('chat.cannotOpenMap');
  String get cannotOpenLink => _m.t('chat.cannotOpenLink');
  String get attachment => _m.t('chat.attachment');

  // 保存到本机
  String get saving => _m.t('chat.saving');
  String savedTo(String location) =>
      _fmt('chat.savedTo', {'location': location});
  String get saveFailed => _m.t('chat.saveFailed');
  String get showInFolder => _m.t('chat.showInFolder');

  // 内容占位标签
  String get richTextTag => _m.t('chat.richTextTag');
  String get topicTagPlain => _m.t('chat.topicTagPlain');
  String topicTag(String value) => _fmt('chat.topicTag', {'value': value});
  String get imageGroupTag => _m.t('chat.imageGroupTag');
  String get placeholderTag => _m.t('chat.placeholderTag');

  // 时间格式
  String yesterdayAt(String hm) => _fmt('chat.yesterdayAt', {'hm': hm});
  String dateMonthDayAt(Object month, Object day, String hm) =>
      _fmt('chat.dateMonthDayAt', {'month': month, 'day': day, 'hm': hm});
  String dateFullAt(Object year, Object month, Object day, String hm) => _fmt(
    'chat.dateFullAt',
    {'year': year, 'month': month, 'day': day, 'hm': hm},
  );
}

final class FlareComposerCopy {
  const FlareComposerCopy(this._m);
  final FlareMessages _m;

  String _fmt(String path, Map<String, Object?> args) {
    var s = _m.t(path);
    args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
    return s;
  }

  // 输入行 / 引用条
  String hint(String name) => _fmt('composer.hint', {'name': name});
  String get multilineHint => _m.t('composer.multilineHint');
  String get expandInput => _m.t('composer.expandInput');
  String get collapse => _m.t('composer.collapse');
  String get cancelReply => _m.t('composer.cancelReply');
  String replyTo(String name) => _fmt('composer.replyTo', {'name': name});
  String get send => _m.t('composer.send');

  // 工具栏 / 附件动作
  String get more => _m.t('composer.more');
  String get mention => _m.t('composer.mention');
  String get richText => _m.t('composer.richText');
  String get voice => _m.t('composer.voice');
  String get image => _m.t('composer.image');
  String get video => _m.t('composer.video');
  String get file => _m.t('composer.file');
  String get emojiSticker => _m.t('composer.emojiSticker');
  String get emojiStickerDesc => _m.t('composer.emojiStickerDesc');
  String get album => _m.t('composer.album');
  String get imageAndVideo => _m.t('composer.imageAndVideo');
  String get albumImageVideo => _m.t('composer.albumImageVideo');
  String get folder => _m.t('composer.folder');
  String get localFile => _m.t('composer.localFile');
  String get localFolder => _m.t('composer.localFolder');
  String get sendMessage => _m.t('composer.sendMessage');
  String get emojiNotWired => _m.t('composer.emojiNotWired');
  String get attachNotWired => _m.t('composer.attachNotWired');
  String get insertNotWired => _m.t('composer.insertNotWired');
  String inDev(String name) => _fmt('composer.inDev', {'name': name});
  String placeholderName(String name) =>
      _fmt('composer.placeholderName', {'name': name});
  String placeholderLabel(String label) =>
      _fmt('composer.placeholderLabel', {'label': label});

  // 表情选择器
  String get emojiSearchHint => _m.t('composer.emojiSearchHint');
  String get emojiAssetsMissing => _m.t('composer.emojiAssetsMissing');
  String get frequentlyUsed => _m.t('composer.frequentlyUsed');
  String get defaultEmoji => _m.t('composer.defaultEmoji');
  String get noWebpInPack => _m.t('composer.noWebpInPack');
  String get moreEmojiPacks => _m.t('composer.moreEmojiPacks');
  String get customEmojiPackPlaceholder =>
      _m.t('composer.customEmojiPackPlaceholder');

  // 富文本格式
  String get indent => _m.t('composer.indent');
  String get increaseIndent => _m.t('composer.increaseIndent');
  String get decreaseIndent => _m.t('composer.decreaseIndent');
  String get bold => _m.t('composer.bold');
  String get italic => _m.t('composer.italic');
  String get strike => _m.t('composer.strike');
  String get inlineCode => _m.t('composer.inlineCode');
  String get codeBlock => _m.t('composer.codeBlock');
  String get heading => _m.t('composer.heading');
  String get quote => _m.t('composer.quote');
  String get bulletList => _m.t('composer.bulletList');
  String get orderedList => _m.t('composer.orderedList');
  String get link => _m.t('composer.link');

  // 业务消息类型（附件构建入口）
  String get location => _m.t('composer.location');
  String get contact => _m.t('composer.contact');
  String get schedule => _m.t('composer.schedule');
  String get task => _m.t('composer.task');
  String get vote => _m.t('composer.vote');
  String get miniProgram => _m.t('composer.miniProgram');
  String get topic => _m.t('composer.topic');
  String get notification => _m.t('composer.notification');
  String get announcement => _m.t('composer.announcement');

  // SDK 消息构建 sheet
  String get sdkMessageType => _m.t('composer.sdkMessageType');
  String get sdkMessageDesc => _m.t('composer.sdkMessageDesc');
  String get close => _m.t('composer.close');
  String get messageType => _m.t('composer.messageType');
  String get cancel => _m.t('composer.cancel');
  String get createAndSend => _m.t('composer.createAndSend');

  // SDK 构建目录:分组
  String get catGroupBase => _m.t('composer.catGroupBase');
  String get catGroupCardLink => _m.t('composer.catGroupCardLink');
  String get catGroupBusiness => _m.t('composer.catGroupBusiness');
  String get catGroupOther => _m.t('composer.catGroupOther');

  // SDK 构建目录:条目标签(中文部分 + 保留英文枚举名)
  String get catThreadReply => _m.t('composer.catThreadReply');
  String get catImageGroup => _m.t('composer.catImageGroup');
  String get catLocation => _m.t('composer.catLocation');
  String get catCard => _m.t('composer.catCard');
  String get catSticker => _m.t('composer.catSticker');
  String get catLinkCard => _m.t('composer.catLinkCard');
  String get catMiniProgram => _m.t('composer.catMiniProgram');
  String get catNotification => _m.t('composer.catNotification');
  String get catVote => _m.t('composer.catVote');
  String get catTask => _m.t('composer.catTask');
  String get catSchedule => _m.t('composer.catSchedule');
  String get catAnnouncement => _m.t('composer.catAnnouncement');
  String get catCustom => _m.t('composer.catCustom');
  String get catPlaceholder => _m.t('composer.catPlaceholder');

  // SDK 构建目录:字段标签 / 占位
  String get fieldBody => _m.t('composer.fieldBody');
  String get fieldImageUrls => _m.t('composer.fieldImageUrls');
  String get fieldImageUrlsHint => _m.t('composer.fieldImageUrlsHint');
  String get fieldDescOptional => _m.t('composer.fieldDescOptional');
  String get fieldMetadata => _m.t('composer.fieldMetadata');
  String get fieldMetadataHint => _m.t('composer.fieldMetadataHint');
  String get fieldLongitude => _m.t('composer.fieldLongitude');
  String get fieldLatitude => _m.t('composer.fieldLatitude');
  String get fieldTitle => _m.t('composer.fieldTitle');
  String get fieldAddress => _m.t('composer.fieldAddress');
  String get fieldMapZoomOptional => _m.t('composer.fieldMapZoomOptional');
  String get fieldSnapshotUrlOptional =>
      _m.t('composer.fieldSnapshotUrlOptional');
  String get fieldSnapshotPathOptional =>
      _m.t('composer.fieldSnapshotPathOptional');
  String get fieldUrlOptional => _m.t('composer.fieldUrlOptional');
  String get fieldExtra => _m.t('composer.fieldExtra');
  String get fieldExtraHint => _m.t('composer.fieldExtraHint');
  String get fieldOptionsPerLine => _m.t('composer.fieldOptionsPerLine');
  String get fieldParticipants => _m.t('composer.fieldParticipants');
  String get fieldStartAfterMinutes => _m.t('composer.fieldStartAfterMinutes');
  String get fieldDurationMinutes => _m.t('composer.fieldDurationMinutes');
  String get fieldBusinessType => _m.t('composer.fieldBusinessType');
  String get scheduleProtoHint => _m.t('composer.scheduleProtoHint');
}

final class FlareConnectionCopy {
  const FlareConnectionCopy(this._m);
  final FlareMessages _m;
  String get syncConversations => _m.t('connection.syncConversations');
  String get syncDetail => _m.t('connection.syncDetail');
  String get disconnected => _m.t('connection.disconnected');
  String get retryHint => _m.t('connection.retryHint');
}

final class FlareSettingsCopy {
  const FlareSettingsCopy(this._m);
  final FlareMessages _m;
  String get title => _m.t('settings.title');
  String get appearance => _m.t('settings.appearance');
  String get language => _m.t('settings.language');
  String get themeSystem => _m.t('settings.themeSystem');
  String get themeLight => _m.t('settings.themeLight');
  String get themeDark => _m.t('settings.themeDark');
  String get storage => _m.t('settings.storage');
  String get accessPinFailed => _m.t('settings.accessPinFailed');
  String get downloadLocation => _m.t('settings.downloadLocation');
  String get downloadLocationChange => _m.t('settings.downloadLocationChange');
  String get downloadLocationReset => _m.t('settings.downloadLocationReset');
  String get downloadLocationFilesApp =>
      _m.t('settings.downloadLocationFilesApp');
  String get downloadLocationUnwritable =>
      _m.t('settings.downloadLocationUnwritable');
  String get downloadLocationUnavailable =>
      _m.t('settings.downloadLocationUnavailable');
  String get mediaCache => _m.t('settings.mediaCache');
  String get notMeasured => _m.t('settings.notMeasured');
  String get clearCache => _m.t('settings.clearCache');
  String get clearCacheConfirm => _m.t('settings.clearCacheConfirm');
  String get cacheCleared => _m.t('settings.cacheCleared');
  String get clearCacheFailed => _m.t('settings.clearCacheFailed');
  String get notificationAlertsNotSaved =>
      _m.t('settings.notificationAlertsNotSaved');
}

final class FlareSdkLabCopy {
  const FlareSdkLabCopy(this._m);
  final FlareMessages _m;
  String get title => _m.t('sdkLab.title');
  String get refresh => _m.t('sdkLab.refresh');
  String get tabDiagnostics => _m.t('sdkLab.tabDiagnostics');
  String get tabEvents => _m.t('sdkLab.tabEvents');
  String get tabMedia => _m.t('sdkLab.tabMedia');
  String get tabCapabilityCall => _m.t('sdkLab.tabCapabilityCall');
  String get clear => _m.t('sdkLab.clear');
  String get eventsEmpty => _m.t('sdkLab.eventsEmpty');
  String get builderEmpty => _m.t('sdkLab.builderEmpty');
  String get clearCache => _m.t('sdkLab.clearCache');
  String get setCacheLimit => _m.t('sdkLab.setCacheLimit');
  String get downloadDir => _m.t('sdkLab.downloadDir');
  String get setLabDir => _m.t('sdkLab.setLabDir');
  String get uploadFile => _m.t('sdkLab.uploadFile');
  String get uploadImage => _m.t('sdkLab.uploadImage');
  String get uploadVideo => _m.t('sdkLab.uploadVideo');
  String get uploadBytes => _m.t('sdkLab.uploadBytes');
  String get pickSourceFile => _m.t('sdkLab.pickSourceFile');
  String get downloadSave => _m.t('sdkLab.downloadSave');
  String get querySavePath => _m.t('sdkLab.querySavePath');
  String get cancelDownload => _m.t('sdkLab.cancelDownload');
  String get deleteRecord => _m.t('sdkLab.deleteRecord');
  String get queryCurrentUser => _m.t('sdkLab.queryCurrentUser');
  String get batchQuery => _m.t('sdkLab.batchQuery');
  String get subscribePresence => _m.t('sdkLab.subscribePresence');
  String get runTemplate => _m.t('sdkLab.runTemplate');
  String get syncConversationSummary => _m.t('sdkLab.syncConversationSummary');
  String get rawConversation => _m.t('sdkLab.rawConversation');
  String get pagedConversation => _m.t('sdkLab.pagedConversation');
  String get noCommandFailures => _m.t('sdkLab.noCommandFailures');
  String get uploadHint => _m.t('sdkLab.uploadHint');
}

final class FlareSearchCopy {
  const FlareSearchCopy(this._m);
  final FlareMessages _m;
  String get title => _m.t('search.title');
  String get inConversation => _m.t('search.inConversation');
  String get global => _m.t('search.global');
  String get keywordHint => _m.t('search.keywordHint');
  String get searchButton => _m.t('search.searchButton');
  String get filterLabel => _m.t('search.filterLabel');
  String get filterAll => _m.t('search.filterAll');
  String get filterText => _m.t('search.filterText');
  String get filterMedia => _m.t('search.filterMedia');
  String get filterImage => _m.t('search.filterImage');
  String get filterVideo => _m.t('search.filterVideo');
  String get filterAudio => _m.t('search.filterAudio');
  String get filterFile => _m.t('search.filterFile');
  String get noResults => _m.t('search.noResults');
  String resultCount(int n) =>
      _m.t('search.resultCount').replaceAll('{count}', '$n');
  String get openInChat => _m.t('search.openInChat');
}

final class FlareDetailsCopy {
  const FlareDetailsCopy(this._m);
  final FlareMessages _m;
  String get title => _m.t('details.title');
  String get emptyTitle => _m.t('details.emptyTitle');
  String get emptyHint => _m.t('details.emptyHint');
  String get sync => _m.t('details.sync');
  String get markRead => _m.t('details.markRead');
  String get markUnread => _m.t('details.markUnread');
  String get pin => _m.t('details.pin');
  String get unpin => _m.t('details.unpin');
  String get mute => _m.t('details.mute');
  String get unmute => _m.t('details.unmute');
  String get archive => _m.t('details.archive');
  String get unarchive => _m.t('details.unarchive');
  String get clearHistory => _m.t('details.clearHistory');
  String get delete => _m.t('details.delete');
  String get statusSection => _m.t('details.statusSection');
  String get extensions => _m.t('details.extensions');
  String get openSdkLab => _m.t('details.openSdkLab');
  String get pinTag => _m.t('details.pinTag');
  String get muteTag => _m.t('details.muteTag');
  String get archivedTag => _m.t('details.archivedTag');
  String membersCount(int n) =>
      _m.t('details.membersCount').replaceAll('{count}', '$n');
  String get notifyAll => _m.t('details.notifyAll');
  String get notifyAllHint => _m.t('details.notifyAllHint');
  String get notifyAllFailed => _m.t('details.notifyAllFailed');
}

const _catalog = <FlareLocale, Map<String, dynamic>>{
  FlareLocale.zhCn: _messagesZhCn,
  FlareLocale.enUs: _messagesEnUs,
};
