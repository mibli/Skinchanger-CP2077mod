import Codeware.UI.*

// ============================================================
// UI-шар: сам попап зі сіткою скінів, повідомлення-попап, дрібні
// текстові хелпери. Логіка/дані (WSSSelectionService,
// WSSInventoryVariants, WSSCommandBridge, WSSBridgeStateService)
// лишаються в Core/WeaponSkinChanger.reds — обидва файли
// компілюються в одному глобальному просторі redscript, тож
// перехресні виклики (WSSSelectionService.Get(), WSSCommandBridge.
// QueueSwap(...) і т.д.) працюють без додаткового import.
//
// ЗМІНА РОЗМІРУ (запит користувача, v2): розмір кнопки-комірки за
// референсом скріншота слоту зброї — 330x100. Задається через
// GetButtonWidth()/GetButtonHeight(), не шукай по всьому файлу.
//
// Висота кнопки задається через GetRootWidget().SetSize(Vector2(...)) —
// це базовий метод inkWidget (той самий клас методів, що вже
// підтверджено працює в цьому проєкті: SetVisible на GetRootWidget()
// нижче, і SetSize на inkCanvas у Core-файлі). SetWidth() лишається
// окремим викликом перед SetSize (як і було раніше) — на випадок,
// якщо Codeware-обгортка SimpleButton.SetWidth робить щось додаткове
// поверх голого inkWidget-розміру (напр. керує внутрішнім
// текст-контейнером), тому не прибираю його, а лише доповнюю.
//
// СТРУКТУРА КОМІРКИ (v2, за скетчем користувача): кожна комірка
// сітки — це окрема inkVerticalPanel, що містить:
//   1) SimpleButton (330x100) — поки що ПУСТА, без тексту й іконки;
//   2) inkText під кнопкою — окремий елемент з назвою скіна.
// Раніше назва писалась прямо в SimpleButton.SetText(), через що
// текст сусідніх кнопок зʼїжджався і вилазив за межі (звідси й
// "LOWDAMAGE FUNCTIONALTESTSPIMP" зі скріншота). Тепер текст живе
// окремо в m_cellLabels і не залежить від внутрішнього рендеру
// кнопки.
//
// ФІКСОВАНИЙ РОЗМІР ПОПАПУ (запит користувача: "має бути фіксованим,
// бо інколи гіпер малі попапи трапляються"): орієнтир від
// користувача — приблизно 1800x1000. Спроба зафіксувати задана через
// GetRootWidget().SetSize(...) на самому попапі (this) в OnCreate —
// ЦЕ НЕ ПІДТВЕРДЖЕНО документацією Codeware, я гуглив і не знайшов
// офіційного SetSize/SetMinSize саме для InMenuPopup/
// InMenuPopupContent. Якщо після цієї зміни попап все одно "дихає"
// або розмір не застосовується — кажи, будемо шукати правильний
// метод через Dump() в CET на інстансі попапу.
// Ланцюжок SetFitToContent(true) (rowPanel -> gridPanel -> контейнер
// попапу) залишений як є для внутрішнього компонування вмісту.
// ============================================================

abstract class WSSUILabels {
  public static func CurrentVariantSuffix(isCrafted: Bool) -> String {
    if isCrafted {
      return WSSLocalization.Text("popup.suffix_crafted_base");
    }

    return WSSLocalization.Text("popup.suffix_current_reroll");
  }
}

class WSSInventoryPopup extends InMenuPopup {
  private let m_content: ref<InMenuPopupContent>;
  private let m_weaponNameText: ref<inkText>;
  private let m_statusText: ref<inkText>;
  private let m_cellButtons: array<ref<SimpleButton>>;
  private let m_cellLabels: array<ref<inkText>>;
  private let m_cellPanels: array<ref<inkVerticalPanel>>;
  private let m_cellHighlights: array<ref<inkRectangle>>;
  private let m_cellIcons: array<ref<inkImage>>;
  private let m_pageIndicatorText: ref<inkText>;
  private let m_prevPageButton: ref<SimpleButton>;
  private let m_nextPageButton: ref<SimpleButton>;
  private let m_allVariants: array<ref<WSSVariantOption>>;
  private let m_currentPage: Int32;
  private let m_pageCount: Int32;
  private let m_commandQueued: Bool;

  // Розмір сторінки сітки — 9 = 3x3, лишається без змін за запитом.
  private func GetPageSize() -> Int32 {
    return 9;
  }

  private func GetGridColumns() -> Int32 {
    return 3;
  }

  // Розмір однієї кнопки-комірки — 330x100, за референсом слоту
  // зброї зі скріншота (image 3). Назва скіна тепер під кнопкою
  // окремим текстом, іконка в саму кнопку ще не додана.
  private func GetButtonWidth() -> Float {
    return 560.0;
  }

  private func GetButtonHeight() -> Float {
    return 180.0;
  }

  // Фіксований розмір самого попапу (запит користувача, орієнтир
  // "на око" зі скріншота: ~1800x1000). Див. коментар на початку
  // файлу — метод фіксації не підтверджений документацією, тестуй
  // в грі.
  private func GetPopupWidth() -> Float {
    return 1800.0;
  }

  private func GetPopupHeight() -> Float {
    return 1000.0;
  }

  // Відступ між комірками сітки — трохи збільшений під новий масштаб
  // кнопок (було 10/10).
  private func GetCellSpacing() -> Float {
    return 16.0;
  }

  private func GetGridTotalWidth() -> Float {
    return this.GetButtonWidth() * Cast<Float>(this.GetGridColumns()) + this.GetCellSpacing() * Cast<Float>(this.GetGridColumns() - 1);
  }

  protected cb func OnCreate() {
    let bridgeState = WSSBridgeStateService.Get();

    super.OnCreate();
    this.m_commandQueued = false;
    this.m_currentPage = 0;
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(true);
    }
    this.BuildContent();

    // Спроба зафіксувати розмір попапу — НЕ підтверджено документацією
    // Codeware (гуглив, офіційного SetSize/SetMinSize на InMenuPopup /
    // InMenuPopupContent не знайшов). Якщо не спрацює або дасть дивний
    // результат — прибираємо/шукаємо інший метод через Dump().
    //!this.GetRootWidget().SetSize(Vector2(this.GetPopupWidth(), this.GetPopupHeight()));
  }

  protected cb func OnUninitialize() -> Bool {
    let bridgeState = WSSBridgeStateService.Get();

    if !this.m_commandQueued && IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(false);
    }
  }

  private func BuildContent() -> Void {
    let selection = WSSSelectionService.Get();
    let content = InMenuPopupContent.Create();
    let container: wref<inkCompoundWidget>;
    let craftedWarningText: ref<inkText>;
    let gridPanel: ref<inkVerticalPanel>;
    let totalWidth: Float = this.GetGridTotalWidth();
    let halfWidth: Float = totalWidth * 0.5;

    content.SetTitle("");
    content.Reparent(this);
    this.m_content = content;
    container = content.GetContainerWidget();
    container.SetFitToContent(true);

    // Row 1: mod title (left) | weapon name (right) — same vertical level
    let titleRow: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    titleRow.SetName(n"WSSTitleRow");
    titleRow.SetFitToContent(false);
    titleRow.SetSize(Vector2(totalWidth, 56.0));
    titleRow.SetMargin(inkMargin(0.0, 0.0, 0.0, 4.0));
    titleRow.Reparent(container);

    let titleLeftCol: ref<inkVerticalPanel> = new inkVerticalPanel();
    titleLeftCol.SetName(n"WSSTitleLeft");
    titleLeftCol.SetFitToContent(false);
    titleLeftCol.SetSize(Vector2(halfWidth, 56.0));
    titleLeftCol.Reparent(titleRow);

    let modTitleText: ref<inkText> = new inkText();
    modTitleText.SetName(n"WSSModTitle");
    modTitleText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    modTitleText.SetFontStyle(n"Medium");
    modTitleText.SetFontSize(40);
    modTitleText.SetFitToContent(true);
    modTitleText.SetTintColor(new HDRColor(0.0, 0.85, 0.85, 1.0));
    modTitleText.SetText("SKIN CHANGER");
    modTitleText.Reparent(titleLeftCol);

    let titleRightCol: ref<inkVerticalPanel> = new inkVerticalPanel();
    titleRightCol.SetName(n"WSSTitleRight");
    titleRightCol.SetFitToContent(false);
    titleRightCol.SetSize(Vector2(halfWidth, 56.0));
    titleRightCol.Reparent(titleRow);

    this.m_weaponNameText = new inkText();
    this.m_weaponNameText.SetName(n"WSSWeaponNameText");
    this.m_weaponNameText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_weaponNameText.SetFontStyle(n"Medium");
    this.m_weaponNameText.SetFontSize(46);
    this.m_weaponNameText.SetFitToContent(true);
    this.m_weaponNameText.SetHAlign(inkEHorizontalAlign.Right);
    this.m_weaponNameText.SetText(IsDefined(selection) ? selection.GetModelLabel() : "");
    this.m_weaponNameText.Reparent(titleRightCol);

    // Row 2: hint text (left) | base ID (right) — same vertical level
    let subtitleRow: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    subtitleRow.SetName(n"WSSSubtitleRow");
    subtitleRow.SetFitToContent(false);
    subtitleRow.SetSize(Vector2(totalWidth, 32.0));
    subtitleRow.SetMargin(inkMargin(0.0, 0.0, 0.0, 16.0));
    subtitleRow.Reparent(container);

    let subtitleLeftCol: ref<inkVerticalPanel> = new inkVerticalPanel();
    subtitleLeftCol.SetName(n"WSSSubtitleLeft");
    subtitleLeftCol.SetFitToContent(false);
    subtitleLeftCol.SetSize(Vector2(halfWidth, 32.0));
    subtitleLeftCol.Reparent(subtitleRow);

    let hintText: ref<inkText> = new inkText();
    hintText.SetName(n"WSSHintText");
    hintText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    hintText.SetFontStyle(n"Regular");
    hintText.SetFontSize(22);
    hintText.SetFitToContent(true);
    hintText.SetTintColor(new HDRColor(0.6, 0.6, 0.6, 1.0));
    hintText.SetText(this.GetHintText(selection));
    hintText.Reparent(subtitleLeftCol);

    let subtitleRightCol: ref<inkVerticalPanel> = new inkVerticalPanel();
    subtitleRightCol.SetName(n"WSSSubtitleRight");
    subtitleRightCol.SetFitToContent(false);
    subtitleRightCol.SetSize(Vector2(halfWidth, 32.0));
    subtitleRightCol.Reparent(subtitleRow);

    let baseIdText: ref<inkText> = new inkText();
    baseIdText.SetName(n"WSSBaseIdText");
    baseIdText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    baseIdText.SetFontStyle(n"Regular");
    baseIdText.SetFontSize(22);
    baseIdText.SetFitToContent(true);
    baseIdText.SetHAlign(inkEHorizontalAlign.Right);
    baseIdText.SetTintColor(new HDRColor(0.55, 0.55, 0.55, 1.0));
    baseIdText.SetText(IsDefined(selection) ? selection.GetBaseId() : "");
    baseIdText.Reparent(subtitleRightCol);

    if IsDefined(selection) && selection.IsCrafted() {
      craftedWarningText = new inkText();
      craftedWarningText.SetName(n"WSSCraftedWarningText");
      craftedWarningText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
      craftedWarningText.SetFontStyle(n"Medium");
      craftedWarningText.SetFontSize(26);
      craftedWarningText.SetFitToContent(true);
      craftedWarningText.SetMargin(inkMargin(0.0, 0.0, 0.0, 20.0));
      craftedWarningText.SetText(WSSLocalization.Text("popup.crafted_warning"));
      craftedWarningText.SetTintColor(new HDRColor(1.0, 0.84, 0.0, 1.0));
      craftedWarningText.Reparent(container);
    }

    this.m_statusText = new inkText();
    this.m_statusText.SetName(n"WSSStatusText");
    this.m_statusText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_statusText.SetFontStyle(n"Regular");
    this.m_statusText.SetFontSize(20);
    this.m_statusText.SetFitToContent(true);
    this.m_statusText.SetMargin(inkMargin(0.0, 0.0, 0.0, 18.0));
    this.m_statusText.SetText("");
    this.m_statusText.Reparent(container);

    let headerSeparator: ref<inkRectangle> = new inkRectangle();
    headerSeparator.SetName(n"WSSHeaderSeparator");
    headerSeparator.SetFitToContent(false);
    headerSeparator.SetSize(Vector2(totalWidth, 2.0));
    headerSeparator.SetTintColor(new HDRColor(0.55, 0.04, 0.04, 1.0));
    headerSeparator.SetMargin(inkMargin(0.0, 0.0, 0.0, 16.0));
    headerSeparator.Reparent(container);

    gridPanel = new inkVerticalPanel();
    gridPanel.SetName(n"WSSGridPanel");
    gridPanel.SetFitToContent(true);
    gridPanel.SetMargin(inkMargin(0.0, 0.0, 0.0, 0.0));
    gridPanel.Reparent(container);

    this.BuildVariantGrid(gridPanel, selection);
    this.BuildFooter(container);
  }

  // Будує ФІКСОВАНУ сітку 3x3 (9 кнопок-комірок) один раз при створенні
  // попапу. Самі кнопки не перестворюються при гортанні сторінок —
  // RefreshGridPage() просто переприв'язує текст/видимість/ціль кліку
  // на вже існуючих кнопках. Це стабільніше за перестворення інкВіджетів
  // щоразу (менше шансів на витік/зайвий Reparent).
  private func BuildVariantGrid(gridPanel: ref<inkVerticalPanel>, selection: ref<WSSSelectionService>) -> Void {
    let pageSize = this.GetPageSize();
    let columns = this.GetGridColumns();
    let rows = pageSize / columns;
    let buttonWidth = this.GetButtonWidth();
    let buttonHeight = this.GetButtonHeight();
    let spacing = this.GetCellSpacing();
    let row: Int32 = 0;
    let col: Int32 = 0;
    let rowPanel: ref<inkHorizontalPanel>;
    let cellPanel: ref<inkVerticalPanel>;
    let button: ref<SimpleButton>;
    let cellLabel: ref<inkText>;

    if !IsDefined(selection) || !selection.HasSelection() {
      this.ShowEmptyGridMessage(gridPanel, WSSLocalization.Text("popup.empty_select_weapon"));
      return;
    }

    if !selection.IsSupported() {
      this.ShowEmptyGridMessage(gridPanel, WSSLocalization.Text("popup.empty_no_family"));
      return;
    }

    this.m_allVariants = WSSInventoryVariants.GetVariants(selection.GetBaseId());
    if ArraySize(this.m_allVariants) == 0 {
      this.ShowEmptyGridMessage(gridPanel, WSSLocalization.Text("popup.empty_no_targets"));
      return;
    }

    this.m_pageCount = (ArraySize(this.m_allVariants) - 1) / pageSize + 1;

    while row < rows {
      rowPanel = new inkHorizontalPanel();
      rowPanel.SetName(n"WSSGridRow");
      rowPanel.SetFitToContent(true);
      rowPanel.SetChildMargin(inkMargin(0.0, 0.0, spacing, spacing));
      rowPanel.Reparent(gridPanel);

      col = 0;
      while col < columns {
        // Комірка = вертикальна панель: кнопка (поки пуста, без тексту
        // й іконки всередині) + окремий inkText з назвою скіна ПІД нею.
        cellPanel = new inkVerticalPanel();
        cellPanel.SetName(n"WSSGridCell");
        cellPanel.SetFitToContent(true);
        cellPanel.SetChildMargin(inkMargin(0.0, 0.0, 0.0, 6.0));
        cellPanel.Reparent(rowPanel);
        ArrayPush(this.m_cellPanels, cellPanel);

        button = SimpleButton.Create();
        button.SetName(n"WSSGridCellButton");
        button.SetText("");
        button.SetWidth(buttonWidth);
        button.GetRootWidget().SetSize(Vector2(buttonWidth, buttonHeight));
        button.RegisterToCallback(n"OnBtnClick", this, n"OnVariantButtonClick");
        button.Reparent(cellPanel, this.GetGameController());
        ArrayPush(this.m_cellButtons, button);

        let cellIcon: ref<inkImage> = new inkImage();
        cellIcon.SetName(n"WSSCellIcon");
        cellIcon.SetFitToContent(false);
        cellIcon.SetSize(Vector2(buttonWidth - 220.0, buttonHeight - 70.0));
        cellIcon.SetHAlign(inkEHorizontalAlign.Center);
        cellIcon.SetVAlign(inkEVerticalAlign.Center);
        cellIcon.SetMargin(inkMargin(110.0, 35.0, 110.0, 35.0));
        cellIcon.SetVisible(false);
        let btnRoot = button.GetRootWidget() as inkCompoundWidget;
        if IsDefined(btnRoot) {
          cellIcon.Reparent(btnRoot);
        }
        ArrayPush(this.m_cellIcons, cellIcon);

        let highlight: ref<inkRectangle> = new inkRectangle();
        highlight.SetName(n"WSSCellHighlight");
        highlight.SetFitToContent(false);
        highlight.SetSize(Vector2(buttonWidth, 3.0));
        highlight.SetTintColor(new HDRColor(0.0, 0.85, 0.85, 1.0));
        highlight.SetVisible(false);
        highlight.Reparent(cellPanel);
        ArrayPush(this.m_cellHighlights, highlight);

        cellLabel = new inkText();
        cellLabel.SetName(n"WSSGridCellLabel");
        cellLabel.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
        cellLabel.SetFontStyle(n"Regular");
        cellLabel.SetFontSize(28);
        cellLabel.SetFitToContent(true);
        cellLabel.SetText("");
        cellLabel.Reparent(cellPanel);
        ArrayPush(this.m_cellLabels, cellLabel);

        col += 1;
      }

      row += 1;
    }

    this.RefreshGridPage();
  }

  private func ShowEmptyGridMessage(gridPanel: ref<inkVerticalPanel>, text: String) -> Void {
    let emptyText = this.CreateInfoText(text);
    emptyText.Reparent(gridPanel);
    this.m_pageCount = 0;
  }

  // Переприв'язує 9 уже існуючих кнопок до варіантів поточної сторінки.
  // Комірки, для яких на останній неповній сторінці не вистачає варіантів,
  // просто ховаються (SetVisible(false)), а не лишаються порожніми.
  private func RefreshGridPage() -> Void {
    let selection = WSSSelectionService.Get();
    let pageSize = this.GetPageSize();
    let startIndex = this.m_currentPage * pageSize;
    let slot: Int32 = 0;
    let variantIndex: Int32;
    let label: String;

    while slot < ArraySize(this.m_cellButtons) {
      variantIndex = startIndex + slot;

      if variantIndex < ArraySize(this.m_allVariants) {
        let isCurrent = IsDefined(selection) && StrCmp(this.m_allVariants[variantIndex].id, selection.GetCurrentVariantId()) == 0;
        label = WSSLocalization.VariantLabel(this.m_allVariants[variantIndex].label);
        if isCurrent && selection.IsCrafted() {
          label = label + WSSLocalization.Text("popup.suffix_crafted_base");
        }
        this.m_cellLabels[slot].SetText(label);
        this.m_cellButtons[slot].SetDisabled(false);
        if slot < ArraySize(this.m_cellHighlights) {
          this.m_cellHighlights[slot].SetVisible(isCurrent);
        }
        if slot < ArraySize(this.m_cellIcons) {
          let variantTDBID = TDBID.Create(this.m_allVariants[variantIndex].id);
          let weaponRecord = TweakDBInterface.GetWeaponItemRecord(variantTDBID);
          let iconLoaded = false;
          if IsDefined(weaponRecord) {
            let hudIcon = weaponRecord.HudIcon();
            if IsDefined(hudIcon) {
              this.m_cellIcons[slot].SetAtlasResource(hudIcon.AtlasResourcePath());
              this.m_cellIcons[slot].SetTexturePart(hudIcon.AtlasPartName());
              iconLoaded = true;
            }
          }
          this.m_cellIcons[slot].SetVisible(iconLoaded);
        }
      } else {
        this.m_cellLabels[slot].SetText("");
        this.m_cellButtons[slot].SetDisabled(true);
        if slot < ArraySize(this.m_cellHighlights) {
          this.m_cellHighlights[slot].SetVisible(false);
        }
        if slot < ArraySize(this.m_cellIcons) {
          this.m_cellIcons[slot].SetVisible(false);
        }
      }

      slot += 1;
    }

    this.RefreshPageIndicator();
  }

  private func RefreshPageIndicator() -> Void {
    if IsDefined(this.m_pageIndicatorText) {
      this.m_pageIndicatorText.SetText(ToString(this.m_currentPage + 1) + " / " + ToString(this.m_pageCount));
    }

    if IsDefined(this.m_prevPageButton) {
      this.m_prevPageButton.SetDisabled(this.m_currentPage <= 0);
    }

    if IsDefined(this.m_nextPageButton) {
      this.m_nextPageButton.SetDisabled(this.m_currentPage >= this.m_pageCount - 1);
    }
  }

  private func BuildFooter(container: wref<inkCompoundWidget>) -> Void {
    let totalWidth: Float = this.GetGridTotalWidth();
    let sectionWidth: Float = totalWidth / 3.0;
    let sectionHeight: Float = 60.0;

    let footerSeparator: ref<inkRectangle> = new inkRectangle();
    footerSeparator.SetName(n"WSSFooterSeparator");
    footerSeparator.SetFitToContent(false);
    footerSeparator.SetSize(Vector2(totalWidth, 2.0));
    footerSeparator.SetTintColor(new HDRColor(0.55, 0.04, 0.04, 1.0));
    footerSeparator.SetMargin(inkMargin(0.0, 16.0, 0.0, 16.0));
    footerSeparator.Reparent(container);

    let footerPanel: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    footerPanel.SetName(n"WSSFooterPanel");
    footerPanel.SetFitToContent(false);
    footerPanel.SetSize(Vector2(totalWidth, sectionHeight));
    footerPanel.SetMargin(inkMargin(0.0, 0.0, 0.0, 8.0));
    footerPanel.Reparent(container);

    // Ліва секція: версія моду
    let leftSection: ref<inkVerticalPanel> = new inkVerticalPanel();
    leftSection.SetName(n"WSSFooterLeft");
    leftSection.SetFitToContent(false);
    leftSection.SetSize(Vector2(sectionWidth, sectionHeight));
    leftSection.Reparent(footerPanel);

    let authorLeftText: ref<inkText> = new inkText();
    authorLeftText.SetName(n"WSSAuthorText");
    authorLeftText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    authorLeftText.SetFontStyle(n"Medium");
    authorLeftText.SetFontSize(28);
    authorLeftText.SetFitToContent(true);
    authorLeftText.SetMargin(inkMargin(0.0, 28.0, 0.0, 0.0));
    authorLeftText.SetTintColor(new HDRColor(0.65, 0.65, 0.65, 1.0));
    authorLeftText.SetText("Author - s1sp");
    authorLeftText.Reparent(leftSection);

    // Центральна секція: < 1/1 > — вміст центрується через HAlign
    let centerSection: ref<inkVerticalPanel> = new inkVerticalPanel();
    centerSection.SetName(n"WSSFooterCenter");
    centerSection.SetFitToContent(false);
    centerSection.SetSize(Vector2(sectionWidth, sectionHeight));
    centerSection.Reparent(footerPanel);

    let centerInner: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    centerInner.SetName(n"WSSFooterCenterInner");
    centerInner.SetFitToContent(true);
    centerInner.SetHAlign(inkEHorizontalAlign.Center);
    centerInner.SetVAlign(inkEVerticalAlign.Center);
    centerInner.SetChildMargin(inkMargin(8.0, 0.0, 8.0, 0.0));
    centerInner.Reparent(centerSection);

    this.m_prevPageButton = SimpleButton.Create();
    this.m_prevPageButton.SetText("<");
    this.m_prevPageButton.SetWidth(60.0);
    this.m_prevPageButton.GetRootWidget().SetSize(Vector2(60.0, 60.0));
    this.m_prevPageButton.RegisterToCallback(n"OnBtnClick", this, n"OnPrevPageClick");
    this.m_prevPageButton.Reparent(centerInner, this.GetGameController());

    this.m_pageIndicatorText = new inkText();
    this.m_pageIndicatorText.SetName(n"WSSPageIndicatorText");
    this.m_pageIndicatorText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_pageIndicatorText.SetFontStyle(n"Regular");
    this.m_pageIndicatorText.SetFontSize(32);
    this.m_pageIndicatorText.SetFitToContent(true);
    this.m_pageIndicatorText.SetVAlign(inkEVerticalAlign.Center);
    this.m_pageIndicatorText.SetText("1 / 1");
    this.m_pageIndicatorText.Reparent(centerInner);

    this.m_nextPageButton = SimpleButton.Create();
    this.m_nextPageButton.SetText(">");
    this.m_nextPageButton.SetWidth(60.0);
    this.m_nextPageButton.GetRootWidget().SetSize(Vector2(60.0, 60.0));
    this.m_nextPageButton.RegisterToCallback(n"OnBtnClick", this, n"OnNextPageClick");
    this.m_nextPageButton.Reparent(centerInner, this.GetGameController());

    // Права секція: автор + close — вміст праворуч через HAlign
    let rightSection: ref<inkVerticalPanel> = new inkVerticalPanel();
    rightSection.SetName(n"WSSFooterRight");
    rightSection.SetFitToContent(false);
    rightSection.SetSize(Vector2(sectionWidth, sectionHeight));
    rightSection.Reparent(footerPanel);

    let rightInner: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    rightInner.SetName(n"WSSFooterRightInner");
    rightInner.SetFitToContent(true);
    rightInner.SetHAlign(inkEHorizontalAlign.Right);
    rightInner.SetVAlign(inkEVerticalAlign.Center);
    rightInner.SetChildMargin(inkMargin(12.0, 0.0, 0.0, 0.0));
    rightInner.Reparent(rightSection);

    let closeButton: ref<SimpleButton> = SimpleButton.Create();
    closeButton.SetName(n"WSSCloseButton");
    closeButton.SetText(WSSLocalization.Text("button.close"));
    closeButton.SetWidth(200.0);
    closeButton.GetRootWidget().SetSize(Vector2(200.0, 60.0));
    let closeRoot = closeButton.GetRootWidget() as inkCompoundWidget;
    if IsDefined(closeRoot) {
      let closeLabel = closeRoot.GetWidgetByPathName(n"text") as inkText;
      if !IsDefined(closeLabel) {
        closeLabel = closeRoot.GetWidgetByPathName(n"label") as inkText;
      }
      if IsDefined(closeLabel) {
        closeLabel.SetFontSize(28);
      }
    }
    closeButton.RegisterToCallback(n"OnBtnClick", this, n"OnCloseButtonClick");
    closeButton.Reparent(rightInner, this.GetGameController());

    this.RefreshPageIndicator();
  }

  private func GetSelectionDescription(selection: ref<WSSSelectionService>) -> String {
    let description: String;

    if !IsDefined(selection) || !selection.HasSelection() {
      return WSSLocalization.Text("popup.selection_none");
    }

    description = WSSLocalization.Text2("popup.selection", "model", selection.GetModelLabel(), "baseId", selection.GetBaseId());
    if selection.IsCrafted() {
      description += WSSLocalization.Text("popup.selection_crafted_suffix");
    }

    return description;
  }

  private func GetHintText(selection: ref<WSSSelectionService>) -> String {
    return WSSLocalization.Text("popup.hint");
  }

  private func CreateInfoText(text: String) -> ref<inkText> {
    let widget = new inkText();
    widget.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    widget.SetFontStyle(n"Regular");
    widget.SetFontSize(24);
    widget.SetFitToContent(true);
    widget.SetText(text);
    return widget;
  }

  private func SetStatusText(text: String) -> Void {
    if IsDefined(this.m_statusText) {
      this.m_statusText.SetText(text);
    }
  }

  private func IsWidgetWithinButton(widget: wref<inkWidget>, button: ref<SimpleButton>) -> Bool {
    let current = widget;
    let root: wref<inkWidget>;

    if !IsDefined(button) {
      return false;
    }

    root = button.GetRootWidget();
    while IsDefined(current) {
      if Equals(current, root) {
        return true;
      }

      current = current.GetParentWidget();
    }

    return false;
  }

  protected cb func OnVariantButtonClick(widget: wref<inkWidget>) {
    let selection = WSSSelectionService.Get();
    let bridgeState = WSSBridgeStateService.Get();
    let pageSize = this.GetPageSize();
    let slot = 0;
    let variantIndex: Int32;

    if !IsDefined(selection) || !selection.HasSelection() {
      this.SetStatusText(WSSLocalization.Text("popup.empty_select_weapon"));
      if IsDefined(bridgeState) {
        bridgeState.SetBridgeActive(false);
      }
      this.Close();
      return;
    }

    while slot < ArraySize(this.m_cellButtons) {
      if this.IsWidgetWithinButton(widget, this.m_cellButtons[slot]) {
        variantIndex = this.m_currentPage * pageSize + slot;
        if variantIndex >= ArraySize(this.m_allVariants) {
          return;
        }

        if WSSCommandBridge.QueueSwap(selection.GetItemKey(), selection.GetBaseId(), this.m_allVariants[variantIndex].id) {
          this.m_commandQueued = true;
          this.Close();
        } else {
          this.SetStatusText(WSSLocalization.Text("popup.status_send_failed"));
        }
        return;
      }
      slot += 1;
    }
  }

  protected cb func OnPrevPageClick(widget: wref<inkWidget>) {
    if this.m_currentPage <= 0 {
      return;
    }

    this.m_currentPage -= 1;
    this.RefreshGridPage();
  }

  protected cb func OnNextPageClick(widget: wref<inkWidget>) {
    if this.m_currentPage >= this.m_pageCount - 1 {
      return;
    }

    this.m_currentPage += 1;
    this.RefreshGridPage();
  }

  protected cb func OnCloseButtonClick(widget: wref<inkWidget>) {
    let bridgeState = WSSBridgeStateService.Get();

    this.m_commandQueued = false;
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(false);
    }

    this.Close();
  }
}

class WSSMessagePopup extends InMenuPopup {
  private let m_content: ref<InMenuPopupContent>;
  private let m_message: String;

  public func SetMessage(message: String) -> Void {
    this.m_message = message;
  }

  protected cb func OnCreate() {
    let content: ref<InMenuPopupContent>;
    let closeButton: ref<SimpleButton>;
    let messageText: ref<inkText>;
    let container: wref<inkCompoundWidget>;

    super.OnCreate();

    content = InMenuPopupContent.Create();
    content.SetTitle(WSSLocalization.Text("popup.title"));
    content.Reparent(this);
    this.m_content = content;
    container = content.GetContainerWidget();
    container.SetFitToContent(true);

    messageText = new inkText();
    messageText.SetName(n"WSSMessageText");
    messageText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    messageText.SetFontStyle(n"Medium");
    messageText.SetFontSize(32);
    messageText.SetFitToContent(true);
    messageText.SetMargin(inkMargin(0.0, 0.0, 0.0, 18.0));
    messageText.SetText(this.m_message);
    messageText.Reparent(container);

    closeButton = SimpleButton.Create();
    closeButton.SetText(WSSLocalization.Text("button.close"));
    closeButton.SetWidth(120.0);
    closeButton.RegisterToCallback(n"OnBtnClick", this, n"OnMessageCloseClick");
    closeButton.Reparent(container, this.GetGameController());
  }

  protected cb func OnMessageCloseClick(widget: wref<inkWidget>) {
    this.Close();
  }
}
