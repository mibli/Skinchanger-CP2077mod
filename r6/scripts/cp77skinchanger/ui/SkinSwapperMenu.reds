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
    let hintText: ref<inkText>;
    let craftedWarningText: ref<inkText>;
    let gridPanel: ref<inkVerticalPanel>;

    // Заголовок мода лишається в нативному титульному барі попапу —
    // він уже стилізований під гру автоматично, без ризику розʼїхатись
    // з рештою UI гри.
    content.SetTitle(WSSLocalization.Text("popup.title"));
    content.Reparent(this);
    this.m_content = content;
    container = content.GetContainerWidget();
    container.SetFitToContent(true);

    // Назва зброї, що змінюється — окремий яскравий рядок під заголовком
    // (відповідає правому верхньому боксу на кресленні "Назва зброї яка
    // змінюється", просто розташований рядком нижче, а не поруч, бо
    // нативний титульний бар не дає легко вставити другий елемент поряд
    // із заголовком — це відоме обмеження, не нова регресія).
    let headerRow: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    let leftHalf: ref<inkVerticalPanel> = new inkVerticalPanel();
    let rightHalf: ref<inkVerticalPanel> = new inkVerticalPanel();
    let halfWidth: Float = this.GetGridTotalWidth() * 0.5;

    headerRow.SetName(n"WSSHeaderRow");
    headerRow.SetFitToContent(false);
    headerRow.SetSize(Vector2(this.GetGridTotalWidth(), 60.0));
    headerRow.SetMargin(inkMargin(0.0, 0.0, 0.0, 20.0));
    headerRow.Reparent(container);

    leftHalf.SetName(n"WSSHeaderLeft");
    leftHalf.SetFitToContent(false);
    leftHalf.SetSize(Vector2(halfWidth, 60.0));
    leftHalf.Reparent(headerRow);

    hintText = new inkText();
    hintText.SetName(n"WSSHintText");
    hintText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    hintText.SetFontStyle(n"Regular");
    hintText.SetFontSize(22);
    hintText.SetFitToContent(true);
    hintText.SetVAlign(inkEVerticalAlign.Center);
    hintText.SetText(this.GetHintText(selection));
    hintText.Reparent(leftHalf);

    rightHalf.SetName(n"WSSHeaderRight");
    rightHalf.SetFitToContent(false);
    rightHalf.SetSize(Vector2(halfWidth, 60.0));
    rightHalf.Reparent(headerRow);

    this.m_weaponNameText = new inkText();
    this.m_weaponNameText.SetName(n"WSSWeaponNameText");
    this.m_weaponNameText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_weaponNameText.SetFontStyle(n"Medium");
    this.m_weaponNameText.SetFontSize(28);
    this.m_weaponNameText.SetFitToContent(true);
    this.m_weaponNameText.SetVAlign(inkEVerticalAlign.Center);
    this.m_weaponNameText.SetHAlign(inkEHorizontalAlign.Right);
    this.m_weaponNameText.SetText(this.GetSelectionDescription(selection));
    this.m_weaponNameText.Reparent(rightHalf);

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

    gridPanel = new inkVerticalPanel();
    gridPanel.SetName(n"WSSGridPanel");
    gridPanel.SetFitToContent(true);
    gridPanel.SetMargin(inkMargin(0.0, 20.0, 0.0, 0.0));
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
        label = WSSLocalization.VariantLabel(this.m_allVariants[variantIndex].label);
        if IsDefined(selection) && StrCmp(this.m_allVariants[variantIndex].id, selection.GetCurrentVariantId()) == 0 {
          label = label + WSSUILabels.CurrentVariantSuffix(selection.IsCrafted());
        }

        // Кнопка лишається порожньою (без тексту й іконки — за
        // запитом користувача, іконка додасться пізніше). Назва
        // скіна пишеться в окремий inkText під кнопкою.
        this.m_cellLabels[slot].SetText(label);
        this.m_cellPanels[slot].SetVisible(true);
      } else {
        this.m_cellLabels[slot].SetText("");
        this.m_cellPanels[slot].SetVisible(false);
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
    let sectionHeight: Float = 50.0;

    let footerPanel: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    footerPanel.SetName(n"WSSFooterPanel");
    footerPanel.SetFitToContent(false);
    footerPanel.SetSize(Vector2(totalWidth, sectionHeight));
    footerPanel.SetMargin(inkMargin(0.0, 24.0, 0.0, 8.0));
    footerPanel.Reparent(container);

    // Ліва секція: версія моду
    let leftSection: ref<inkVerticalPanel> = new inkVerticalPanel();
    leftSection.SetName(n"WSSFooterLeft");
    leftSection.SetFitToContent(false);
    leftSection.SetSize(Vector2(sectionWidth, sectionHeight));
    leftSection.Reparent(footerPanel);

    let versionText: ref<inkText> = new inkText();
    versionText.SetName(n"WSSVersionText");
    versionText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    versionText.SetFontStyle(n"Regular");
    versionText.SetFontSize(20);
    versionText.SetFitToContent(true);
    versionText.SetVAlign(inkEVerticalAlign.Center);
    versionText.SetText("v" + WSSLocalization.Text("mod.version"));
    versionText.Reparent(leftSection);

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
    this.m_prevPageButton.RegisterToCallback(n"OnBtnClick", this, n"OnPrevPageClick");
    this.m_prevPageButton.Reparent(centerInner, this.GetGameController());

    this.m_pageIndicatorText = new inkText();
    this.m_pageIndicatorText.SetName(n"WSSPageIndicatorText");
    this.m_pageIndicatorText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_pageIndicatorText.SetFontStyle(n"Regular");
    this.m_pageIndicatorText.SetFontSize(22);
    this.m_pageIndicatorText.SetFitToContent(true);
    this.m_pageIndicatorText.SetVAlign(inkEVerticalAlign.Center);
    this.m_pageIndicatorText.SetText("1 / 1");
    this.m_pageIndicatorText.Reparent(centerInner);

    this.m_nextPageButton = SimpleButton.Create();
    this.m_nextPageButton.SetText(">");
    this.m_nextPageButton.SetWidth(60.0);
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

    let authorText: ref<inkText> = new inkText();
    authorText.SetName(n"WSSAuthorText");
    authorText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    authorText.SetFontStyle(n"Regular");
    authorText.SetFontSize(20);
    authorText.SetFitToContent(true);
    authorText.SetVAlign(inkEVerticalAlign.Center);
    authorText.SetText(WSSLocalization.Text("mod.author"));
    authorText.Reparent(rightInner);

    let closeButton: ref<SimpleButton> = SimpleButton.Create();
    closeButton.SetName(n"WSSCloseButton");
    closeButton.SetText(WSSLocalization.Text("button.close"));
    closeButton.SetWidth(120.0);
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
