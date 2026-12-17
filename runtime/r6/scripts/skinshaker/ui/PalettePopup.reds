// Lightweight native picker. The renderer and the inventory icon resolver
// remain independent; these images are only the selectable finish thumbnails.
public abstract class SSPaletteThumb {
  public static func Apply(id: TweakDBID, image: ref<inkImage>) -> Bool {
    let rec = TweakDBInterface.GetItemRecord(id);
    if !IsDefined(rec) { return false; };
    let path = TweakDBInterface.GetString(id + t".iconPath", "");
    if StrLen(path) == 0 {
      path = UIInventoryItemsManager.ResolveItemIconName(id, rec, GetPlayer(GetGameInstance()));
    };
    if StrLen(path) == 0 { return false; };
    let icon = TweakDBInterface.GetUIIconRecord(TDBID.Create(path));
    if !IsDefined(icon) && !StrBeginsWith(path, "UIIcon.") {
      icon = TweakDBInterface.GetUIIconRecord(TDBID.Create("UIIcon." + path));
    };
    if !IsDefined(icon) || !ResRef.IsValid(icon.AtlasResourcePath()) || Equals(icon.AtlasPartName(), n"") { return false; };
    image.SetAtlasResource(icon.AtlasResourcePath());
    image.SetTexturePart(icon.AtlasPartName());
    return true;
  }
}

public class SSPalettePopup extends InMenuPopup {
  private let m_command: ref<SSPaletteCommand>;
  private let m_options: array<ref<SSVariantOption>>;
  private let m_buttons: array<ref<SimpleButton>>;
  private let m_icons: array<ref<inkImage>>;
  private let m_content: ref<InMenuPopupContent>;
  private let m_pageLabel: ref<inkText>;
  private let m_prev: ref<SimpleButton>;
  private let m_next: ref<SimpleButton>;
  private let m_page: Int32;
  private let m_current: TweakDBID;
  private let m_closing: Bool;
  private let m_hidden: Bool;
  private let m_apply: Bool;

  public func Setup(command: ref<SSPaletteCommand>, options: array<ref<SSVariantOption>>) -> Void {
    this.m_command = command;
    this.m_options = [SSVariantOption.Create("original", "Original appearance")];
    let option: ref<SSVariantOption>;
    for option in options { ArrayPush(this.m_options, option); };
    if command.isScope {
      let scopes = SSRuntimeScopeSystem.Get();
      if IsDefined(scopes) { this.m_current = scopes.Variant(command.scope); };
    } else {
      let weapons = SSRuntimeWeaponSystem.Get();
      if IsDefined(weapons) { this.m_current = weapons.Variant(command.weapon); };
    };
  }

  protected cb func OnCreate() {
    super.OnCreate();
    if IsDefined(this.m_container) {
      this.m_container.SetAnchor(inkEAnchor.Centered);
      this.m_container.SetAnchorPoint(Vector2(0.5, 0.5));
      this.m_container.SetMargin(inkMargin(0.0, 0.0, 0.0, 0.0));
    };
    this.m_content = InMenuPopupContent.Create();
    this.m_content.SetTitle(this.m_command.isScope ? "Scope appearance" : "Weapon appearance");
    this.m_content.Reparent(this);
    let panel = this.m_content.GetContainerWidget();
    panel.SetFitToContent(true);
    let row: ref<inkHorizontalPanel>;
    let cell: ref<inkVerticalPanel>;
    let icon: ref<inkImage>;
    let button: ref<SimpleButton>;
    let i: Int32 = 0;
    while i < 9 {
      if i % 3 == 0 {
        row = new inkHorizontalPanel();
        row.SetFitToContent(true);
        row.SetChildMargin(inkMargin(0.0, 0.0, 14.0, 12.0));
        row.Reparent(panel);
      };
      cell = new inkVerticalPanel();
      cell.SetFitToContent(true);
      cell.Reparent(row);
      icon = new inkImage();
      icon.SetFitToContent(false);
      icon.SetSize(this.m_command.isScope ? Vector2(260.0, 180.0) : Vector2(320.0, 124.0));
      icon.SetHAlign(inkEHorizontalAlign.Center);
      icon.SetInteractive(false);
      icon.Reparent(cell);
      button = SimpleButton.Create();
      button.SetWidth(340.0);
      button.RegisterToCallback(n"OnBtnClick", this, n"OnSSChoose");
      button.Reparent(cell, this.GetGameController());
      ArrayPush(this.m_icons, icon);
      ArrayPush(this.m_buttons, button);
      i += 1;
    };
    row = new inkHorizontalPanel();
    row.SetFitToContent(true);
    row.SetChildMargin(inkMargin(0.0, 12.0, 14.0, 0.0));
    row.Reparent(panel);
    this.m_prev = SimpleButton.Create();
    this.m_prev.SetText("Previous");
    this.m_prev.SetWidth(220.0);
    this.m_prev.RegisterToCallback(n"OnBtnClick", this, n"OnSSPrev");
    this.m_prev.Reparent(row, this.GetGameController());
    this.m_pageLabel = new inkText();
    this.m_pageLabel.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_pageLabel.SetFontStyle(n"Medium");
    this.m_pageLabel.SetFontSize(32);
    this.m_pageLabel.SetFitToContent(true);
    this.m_pageLabel.SetVAlign(inkEVerticalAlign.Center);
    this.m_pageLabel.Reparent(row);
    this.m_next = SimpleButton.Create();
    this.m_next.SetText("Next");
    this.m_next.SetWidth(220.0);
    this.m_next.RegisterToCallback(n"OnBtnClick", this, n"OnSSNext");
    this.m_next.Reparent(row, this.GetGameController());
    button = SimpleButton.Create();
    button.SetText("Close");
    button.SetWidth(220.0);
    button.RegisterToCallback(n"OnBtnClick", this, n"OnSSClose");
    button.Reparent(row, this.GetGameController());
    this.DrawPage();
  }

  private func DrawPage() -> Void {
    let i: Int32 = 0;
    let index: Int32;
    let id: TweakDBID;
    let current: Bool;
    let option: ref<SSVariantOption>;
    while i < ArraySize(this.m_buttons) {
      index = this.m_page * 9 + i;
      this.m_buttons[i].GetRootWidget().SetVisible(index < ArraySize(this.m_options));
      this.m_icons[i].SetVisible(false);
      if index < ArraySize(this.m_options) {
        option = this.m_options[index];
        if Equals(option.id, "original") {
          id = ItemID.GetTDBID(this.m_command.isScope ? this.m_command.scope : this.m_command.weapon);
          current = !TDBID.IsValid(this.m_current);
        } else {
          id = TDBID.Create(option.id);
          current = id == this.m_current;
        };
        this.m_icons[i].SetVisible(SSPaletteThumb.Apply(id, this.m_icons[i]));
        this.m_buttons[i].SetText((current ? "* " : "") + option.label);
      };
      i += 1;
    };
    this.m_pageLabel.SetText(ToString(this.m_page + 1) + " / " + ToString((ArraySize(this.m_options) + 8) / 9));
    this.m_prev.GetRootWidget().SetVisible(this.m_page > 0);
    this.m_next.GetRootWidget().SetVisible((this.m_page + 1) * 9 < ArraySize(this.m_options));
  }

  protected cb func OnSSPrev(widget: wref<inkWidget>) {
    if !this.m_closing && this.m_page > 0 { this.m_page -= 1; this.DrawPage(); };
  }
  protected cb func OnSSNext(widget: wref<inkWidget>) {
    if !this.m_closing && (this.m_page + 1) * 9 < ArraySize(this.m_options) { this.m_page += 1; this.DrawPage(); };
  }
  protected cb func OnSSClose(widget: wref<inkWidget>) { this.Close(); }

  protected cb func OnSSChoose(widget: wref<inkWidget>) {
    if this.m_closing { return; };
    let i: Int32 = 0;
    let index: Int32;
    let current: wref<inkWidget>;
    while i < ArraySize(this.m_buttons) {
      current = widget;
      while IsDefined(current) {
        if Equals(current, this.m_buttons[i].GetRootWidget()) {
          index = this.m_page * 9 + i;
          if index < ArraySize(this.m_options) {
            this.m_command.target = this.m_options[index].id;
            this.m_apply = true;
            this.Close();
          };
          return;
        };
        current = current.GetParentWidget();
      };
      i += 1;
    };
  }

  public func Close() {
    if this.m_closing { return; };
    this.m_closing = true;
    super.Close();
  }

  protected cb func OnShowFinish(animProxy: ref<inkAnimProxy>) -> Bool {
    if this.m_closing { return true; };
    return super.OnShowFinish(animProxy);
  }

  protected cb func OnHidden() {
    if this.m_hidden { return; };
    this.m_hidden = true;
    super.OnHidden();
    let service = SSPaletteService.Get();
    if IsDefined(service) {
      if this.m_apply { service.Queue(this.m_command); };
      service.ClearPopup(this);
    };
  }
  protected cb func OnUninitialize() -> Bool {
    // Cancelled popups never enqueue an application.
    let service = SSPaletteService.Get();
    if IsDefined(service) { service.ClearPopup(this); };
    return true;
  }
}
