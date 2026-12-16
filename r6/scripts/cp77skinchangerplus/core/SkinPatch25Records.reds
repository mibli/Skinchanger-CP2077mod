// Game patch 2.5 (1.6.6): the Boar Carver's own look for every plain throwing knife.
//
// Items.Preset_Knife_Boar_Carver (2.5, "Boar Carver") is a plain (non-iconic) throwing knife of the Preset_Knife_Default
// family wearing a new look "tw3" (visualTag Witcher_Knife) in w_knife_appearances.app. Plain looks are pinned records
// named Items.SCP_<vanilla record>__<look> (skinchangerplus.yaml, which is generated and must not be regenerated), so
// this one record is made here, the same way: the vanilla record with appearanceName pinned. It needs the 2.5 record,
// so it is made only when that exists.
//
// iconPath = the game's own inventory icon for the look (our own icon is not packed for it).
// scpSkinIconPart = its picker picture in SkinChangerPlus_Thumbs25.archive (thumbs-prototype\scripts\pack_25_atlas.py).
// scpLookNameFrom = the record whose in-game name labels the picker cell ("Boar Carver" in the player's language)
// instead of the look's file name "tw3". Unlike scpLookFrom it does not mark the cell as an iconic look.
//
// Coronation and Sihil (iconic) come through tools\make-iconic-records.py (SkinIconicRecords.reds) with the other
// iconics, from tools\index-additions-2.5.json.
public class SCPPatch25Records extends ScriptableTweak {
  protected cb func OnApply() -> Void {
    // 1.6.6-test7: the records this made are static yaml now (r6/tweaks/*skinchangerplus_*.yaml,
    // tools/make-static-records.py) so they survive another mod's script compile error.
  }

  private func Pin(id: String, baseName: String, look: CName, icon: String, part: CName) -> Void {
    let base: TweakDBID = TDBID.Create(baseName);
    if !IsDefined(TweakDBInterface.GetRecord(base)) {
      return;                       // not game 2.5: nothing to make
    }
    if IsDefined(TweakDBInterface.GetRecord(TDBID.Create(id))) {
      return;
    }
    if !TweakDBManager.CloneRecord(StringToName(id), base) {
      return;
    }
    TweakDBManager.SetFlat(StringToName(id + ".appearanceName"), ToVariant(look));
    TweakDBManager.SetFlat(StringToName(id + ".iconPath"), ToVariant(icon));
    TweakDBManager.SetFlat(StringToName(id + ".scpSkinIconPart"), ToVariant(part));
    TweakDBManager.SetFlat(StringToName(id + ".scpLookNameFrom"), ToVariant(baseName));
    TweakDBManager.UpdateRecord(TDBID.Create(id));
  }
}
