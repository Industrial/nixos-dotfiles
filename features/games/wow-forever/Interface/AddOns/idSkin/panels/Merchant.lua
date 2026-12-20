-- idSkin panel "merchant": the vendor frame, its buy and buyback tabs.
--
-- Frame names assumed (WoW Forever, Interface 16001), each guarded:
--   MerchantFrame          the panel, a UIPanelWindows key (Blizzard_UIPanels / MerchantFrame.xml).
--   MerchantFrameTab1, MerchantFrameTab2
--                          "Merchant" and "Buyback", hanging BELOW the panel (PanelTemplates,
--                          MerchantFrame.numTabs = 2): the walk finds them, tabEdge = "TOP"; the
--                          engine's PanelTemplates_UpdateTabs hook keeps the selection current.
--   MerchantItem1..N, MerchantBuyBackItem
--                          item slots: their ItemButtons carry icons, so the walk leaves them alone
--                          (the icon-button rule); the page arrows (MerchantNextPageButton,
--                          MerchantPrevPageButton) keep their art (the toggle rule).
--   MerchantFrame.Inset    handled by the pipeline (Inset.NineSlice, Inset.Bg).
--   MerchantMoneyInset, MerchantExtraCurrencyInset (globals or .MoneyInset / .ExtraCurrencyInset)
--                          the money strip's insets: NineSlice and Bg hidden, chrome stripped.
--   title                  kit.title (TitleContainer.TitleText, MerchantFrameTitleText).
local idSkin = _G.idSkin

local INSETS = {
  { key = "MoneyInset", global = "MerchantMoneyInset" },
  { key = "ExtraCurrencyInset", global = "MerchantExtraCurrencyInset" },
}

idSkin.Panel{
  key = "merchant",
  frame = "MerchantFrame",
  tabEdge = "TOP",
  extras = function(frame, kit)
    for _, spec in ipairs(INSETS) do
      local inset = kit.child(frame, spec.key) or kit.child(_G, spec.global)
      if inset then
        kit.hide(kit.child(inset, "NineSlice"), frame)
        kit.hide(kit.child(inset, "Bg"), frame)
        kit.stripChrome(inset, nil, frame)
      end
    end
    kit.title(frame)
  end,
}
