// 1.7.10-test6 ARCHIVEXL NOTICE (snowsnarck, Nexus: ArchiveXL never loaded in his game for weeks and the only sign
// was a CET log line, so he never knew). When look_tag_fallback.lua finds ArchiveXL not running (or older than the
// first 2.5 build) it still sets the katana / secret looks back and logs that line, and now ALSO asks this service
// once per game start to show one HUD warning line ("popup.archivexl_missing", all 18 languages) a few seconds into
// free play (init.lua decides when: save loaded, no menu, no scene). Same HUD line the game uses for its own short
// warnings and More Weapon Loadouts uses for its loadout message: it never takes input and fades out by itself.
// Test without breaking ArchiveXL: GetMod("SkinChangerPlus").test_axl_notice() in the CET console.

public class SCPArchiveXLNotice extends ScriptableService {
  public func Show() -> Bool {
    let bb: ref<IBlackboard> = GameInstance.GetBlackboardSystem(GetGameInstance()).Get(GetAllBlackboardDefs().UI_Notifications);
    let msg: SimpleScreenMessage;
    if !IsDefined(bb) {
      return false;
    }
    msg.isShown = true;
    msg.duration = 10.0;
    msg.message = SCPLocalization.Text("popup.archivexl_missing");
    msg.type = SimpleMessageType.Neutral;
    bb.SetVariant(GetAllBlackboardDefs().UI_Notifications.WarningMessage, ToVariant(msg), true);
    return true;
  }
}
