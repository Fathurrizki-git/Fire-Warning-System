#include "lcd_ui.h"
#include <Wire.h>

bool LcdUi::begin() {
  const uint8_t addrs[] = {0x27, 0x3F};
  for (uint8_t a : addrs) {
    Wire.beginTransmission(a);
    if (Wire.endTransmission() == 0) {
      _addr = a;
      break;
    }
  }
  if (_addr == 0) _addr = 0x27;

  _lcd = new LiquidCrystal_I2C(_addr, LCD_COLS, LCD_ROWS);
#ifdef FDB_LIQUID_CRYSTAL_I2C_H
  _lcd->begin();
#else
  _lcd->init();
#endif
  _lcd->backlight();
  return true;
}

void LcdUi::printRow(uint8_t row, const char *text) {
  if (!_lcd || row >= LCD_ROWS) return;
  char buf[LCD_COLS + 1];
  snprintf(buf, sizeof(buf), "%-*.*s", LCD_COLS, LCD_COLS, text);
  _lcd->setCursor(0, row);
  _lcd->print(buf);
}

void LcdUi::showBoot(const char *line0, const char *line1) {
  printRow(0, line0);
  printRow(1, line1);
}

void LcdUi::render(const SensorSample &s, const EvalResult &e, bool relayOn, bool cloudOnline, uint32_t nowMs) {
  if (nowMs - _lastRenderMs < 350) return;
  _lastRenderMs = nowMs;

  if (nowMs - _lastPageMs >= LCD_PAGE_MS) {
    _lastPageMs = nowMs;
    _page = (_page + 1) % 2;
  }

  const char *stShort = "NORM";
  if (e.confirmed == SystemStatus::KEBAKARAN)    stShort = e.isLatched ? "FIRE*" : "FIRE!";
  else if (e.confirmed == SystemStatus::WASPADA) stShort = "WARN ";
  else if (e.confirmed == SystemStatus::FAULT)   stShort = "FAULT";

  char row0[24];
  snprintf(row0, sizeof(row0), "%s R:%d %s",
           stShort, relayOn ? 1 : 0, cloudOnline ? "NET:OK" : "LOCAL");
  printRow(0, row0);

#if LCD_ROWS >= 4
  char row1[24], row2[24], row3[24];
  snprintf(row1, sizeof(row1), "Flm:%3.0f%% (%4.2fV)", e.flamePct, s.flameVolt);
  snprintf(row2, sizeof(row2), "Smk:%3.0f%% (%4.2fV)%s", e.smokePct, s.smokeVolt, s.mq2WarmingUp ? "*" : "");
  snprintf(row3, sizeof(row3), "T:%4.1fC %+4.1fC/m", s.temperatureC, s.tempRorCMin);
  printRow(1, row1);
  printRow(2, row2);
  printRow(3, row3);
#else
  char row1[24];
  if (_page == 0) {
    snprintf(row1, sizeof(row1), "F:%2.0f%% S:%2.0f%%%s",
             e.flamePct, e.smokePct, s.mq2WarmingUp ? "*" : "");
  } else {
    snprintf(row1, sizeof(row1), "T:%4.1fC %+4.1f/m",
             s.temperatureC, s.tempRorCMin);
  }
  printRow(1, row1);
#endif
}
