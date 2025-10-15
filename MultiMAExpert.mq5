//+------------------------------------------------------------------+
//|                                                  MultiMAExpert.mq5 |
//|                        Copyright 2024, MetaQuotes Software Corp. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024, MetaQuotes Software Corp."
#property link      "https://www.mql5.com"
#property version   "1.00"

//+------------------------------------------------------------------+
//| Includes and Enums                                               |
//+------------------------------------------------------------------+
#include <Trade/Trade.mqh>

enum ENUM_MA_TYPE
{
   ALMA,    // ALMA
   TEMA,    // TEMA
   HULL     // Hull MA
};

enum ENUM_TRADE_SIGNAL
{
   SIGNAL_NONE,
   SIGNAL_BUY,
   SIGNAL_SELL
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
//--- MA Settings
input ENUM_MA_TYPE                 MA_Type = ALMA;
input int                          MA_Period = 20;
input int                          MA_Offset = 0;
input double                       MA_Sigma = 6.0;
input double                       MA_OffsetRatio = 0.85;

//--- Timeframe Settings
input ENUM_TIMEFRAMES              HigherTimeframe = PERIOD_H1;

//--- RSI Filter
input bool                         Use_RSI_Filter = true;
input int                          RSI_Period = 28;
input double                       RSI_Long_Min = 35.0;
input double                       RSI_Short_Max = 65.0;

//--- Trading Settings
input double                       FixedLots = 0.1;
input bool                         RiskBasedLots = true;
input double                       RiskPercent = 2.0;
input double                       MaximumLots = 1.0;

//--- Take Profit & Stop Loss
input double                       TP1_Ratio = 0.5;
input double                       TP2_Ratio = 1.0;
input double                       TP3_Ratio = 2.0;
input double                       SL_Ratio = 1.0;
input bool                         Use_Trailing_Stop = true;
input int                          Trailing_Stop_Points = 200;

//--- Alerts
input bool                         EnablePopUpAlerts = true;
input bool                         EnableEmailAlerts = false;
input bool                         EnableTelegramAlerts = false;
input string                       TelegramBotToken = "";
input string                       TelegramChatID = "";

//--- Display Settings
input bool                         Show_Supply_Demand = true;
input bool                         Show_ZigZag = true;
input bool                         Show_SR_Lines = true;
input bool                         Show_Info_Panel = true;

//+------------------------------------------------------------------+
//| Global Variables                                                 |
//+------------------------------------------------------------------+
CTrade             trade;
double             almaBuffer[];
double             higherAlmaBuffer[];
double             rsiBuffer[];
double             zigzagBuffer[];
int                almaHandle;
int                higherAlmaHandle;
int                rsiHandle;
int                zigzagHandle;
ENUM_TRADE_SIGNAL  lastSignal;
datetime           lastAlertTime;
double             dailyProfit;
int                activePositions;
string             panelName;
double             currentSL;
double             currentTP1, currentTP2, currentTP3;
double             entryPrice;

//+------------------------------------------------------------------+
//| Expert Initialization Function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   Print("Initializing MultiMA Expert Advisor...");

   // التحقق من أن WebRequest مسموح
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
   {
      Print("WebRequest not allowed - Check 'Allow WebRequest' in EA properties");
      EnableTelegramAlerts = false;
   }

   // Initialize indicators
   if(!InitializeIndicators())
   {
      Print("Failed to initialize indicators!");
      return INIT_FAILED;
   }

   // Set trade parameters
   trade.SetExpertMagicNumber(12345);
   trade.SetDeviationInPoints(10);
   trade.SetTypeFillingBySymbol(Symbol());

   // Initialize arrays
   ArraySetAsSeries(almaBuffer, true);
   ArraySetAsSeries(higherAlmaBuffer, true);
   ArraySetAsSeries(rsiBuffer, true);
   ArraySetAsSeries(zigzagBuffer, true);

   lastSignal = SIGNAL_NONE;
   lastAlertTime = 0;
   dailyProfit = 0.0;
   activePositions = 0;

   // Create info panel
   if(Show_Info_Panel)
      CreateInfoPanel();

   Print("Expert Advisor initialized successfully");
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert Deinitialization Function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   Print("Deinitializing Expert Advisor...");

   // Clean up objects
   ObjectsDeleteAll(0, -1, -1);

   // Release indicator handles
   if(almaHandle != INVALID_HANDLE)
      IndicatorRelease(almaHandle);
   if(higherAlmaHandle != INVALID_HANDLE)
      IndicatorRelease(higherAlmaHandle);
   if(rsiHandle != INVALID_HANDLE)
      IndicatorRelease(rsiHandle);
   if(zigzagHandle != INVALID_HANDLE)
      IndicatorRelease(zigzagHandle);
}

//+------------------------------------------------------------------+
//| Expert Tick Function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   // Update indicator buffers
   if(!UpdateBuffers())
      return;

   // Check for new trading signals
   CheckForSignals();

   // Manage open positions
   ManagePositions();

   // Update supply/demand zones
   if(Show_Supply_Demand)
      UpdateSupplyDemandZones();

   // Update info panel
   if(Show_Info_Panel)
      UpdateInfoPanel();
}

//+------------------------------------------------------------------+
//| Initialize Indicators                                            |
//+------------------------------------------------------------------+
bool InitializeIndicators()
{
   // Create ALMA indicator based on selected type
   switch(MA_Type)
   {
      case ALMA:
         almaHandle = iCustom(_Symbol, _Period, "Examples\\ALMA", MA_Period, MA_Offset, MA_Sigma, MA_OffsetRatio);
         higherAlmaHandle = iCustom(_Symbol, HigherTimeframe, "Examples\\ALMA", MA_Period, MA_Offset, MA_Sigma, MA_OffsetRatio);
         break;

      case TEMA:
         // استخدام المتوسط المتحرك العادي كبديل
         almaHandle = iMA(_Symbol, _Period, MA_Period, MA_Offset, MODE_EMA, PRICE_CLOSE);
         higherAlmaHandle = iMA(_Symbol, HigherTimeframe, MA_Period, MA_Offset, MODE_EMA, PRICE_CLOSE);
         break;

      case HULL:
         almaHandle = iCustom(_Symbol, _Period, "Examples\\Hull Moving Average", MA_Period, MA_Offset);
         higherAlmaHandle = iCustom(_Symbol, HigherTimeframe, "Examples\\Hull Moving Average", MA_Period, MA_Offset);
         break;
   }

   // Create RSI indicator
   rsiHandle = iRSI(_Symbol, _Period, RSI_Period, PRICE_CLOSE);

   // Create ZigZag indicator
   if(Show_ZigZag)
      zigzagHandle = iCustom(_Symbol, _Period, "Examples\\ZigZag", 12, 5, 3);

   if(almaHandle == INVALID_HANDLE || rsiHandle == INVALID_HANDLE)
   {
      Print("Error creating indicator handles");
      return false;
   }

   return true;
}

//+------------------------------------------------------------------+
//| Update Indicator Buffers                                         |
//+------------------------------------------------------------------+
bool UpdateBuffers()
{
   // Copy ALMA values
   if(CopyBuffer(almaHandle, 0, 0, 3, almaBuffer) < 3)
      return false;

   // Copy higher timeframe ALMA
   if(higherAlmaHandle != INVALID_HANDLE && CopyBuffer(higherAlmaHandle, 0, 0, 3, higherAlmaBuffer) < 3)
      return false;

   // Copy RSI values
   if(CopyBuffer(rsiHandle, 0, 0, 3, rsiBuffer) < 3)
      return false;

   // Copy ZigZag values if enabled
   if(Show_ZigZag && zigzagHandle != INVALID_HANDLE)
      CopyBuffer(zigzagHandle, 0, 0, 50, zigzagBuffer);

   return true;
}

//+------------------------------------------------------------------+
//| Check for Trading Signals                                        |
//+------------------------------------------------------------------+
void CheckForSignals()
{
   double currentPrice = (SymbolInfoDouble(_Symbol, SYMBOL_ASK) + SymbolInfoDouble(_Symbol, SYMBOL_BID)) / 2.0;
   double prevPrice = (iHigh(_Symbol, _Period, 1) + iLow(_Symbol, _Period, 1)) / 2.0;
   double almaValue = almaBuffer[0];
   double prevAlma = almaBuffer[1];
   double higherAlma = higherAlmaBuffer[0];
   double rsiValue = rsiBuffer[0];

   // Check RSI filter conditions
   bool rsiLongOK = !Use_RSI_Filter || (rsiValue > RSI_Long_Min && rsiValue < 70.0);
   bool rsiShortOK = !Use_RSI_Filter || (rsiValue < RSI_Short_Max && rsiValue > 30.0);

   // Check price crossover with ALMA
   bool priceCrossAbove = prevPrice <= prevAlma && currentPrice > almaValue;
   bool priceCrossBelow = prevPrice >= prevAlma && currentPrice < almaValue;

   // Check higher timeframe alignment
   bool higherTFBullish = currentPrice > higherAlma;
   bool higherTFBearish = currentPrice < higherAlma;

   ENUM_TRADE_SIGNAL newSignal = SIGNAL_NONE;

   // Generate buy signal
   if(priceCrossAbove && higherTFBullish && rsiLongOK)
   {
      newSignal = SIGNAL_BUY;
   }
   // Generate sell signal
   else if(priceCrossBelow && higherTFBearish && rsiShortOK)
   {
      newSignal = SIGNAL_SELL;
   }

   // Process new signal
   if(newSignal != SIGNAL_NONE && newSignal != lastSignal)
   {
      ProcessSignal(newSignal, currentPrice, almaValue);
      lastSignal = newSignal;
   }
}

//+------------------------------------------------------------------+
//| Process Trading Signal                                           |
//+------------------------------------------------------------------+
void ProcessSignal(ENUM_TRADE_SIGNAL signal, double price, double almaLevel)
{
   double lotSize = CalculateLotSize();
   double sl = 0.0, tp1 = 0.0, tp2 = 0.0, tp3 = 0.0;
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

   if(signal == SIGNAL_BUY)
   {
      sl = price - (price - almaLevel) * SL_Ratio;
      tp1 = price + (price - sl) * TP1_Ratio;
      tp2 = price + (price - sl) * TP2_Ratio;
      tp3 = price + (price - sl) * TP3_Ratio;

      if(trade.Buy(lotSize, _Symbol, 0, sl, tp3, "MultiMA Buy"))
      {
         entryPrice = price;
         currentSL = sl;
         currentTP1 = tp1;
         currentTP2 = tp2;
         currentTP3 = tp3;

         DrawTradeLines(price, sl, tp1, tp2, tp3, clrGreen);
         SendAlert("BUY Signal - Price: " + DoubleToString(price, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS)));
      }
   }
   else if(signal == SIGNAL_SELL)
   {
      sl = price + (almaLevel - price) * SL_Ratio;
      tp1 = price - (sl - price) * TP1_Ratio;
      tp2 = price - (sl - price) * TP2_Ratio;
      tp3 = price - (sl - price) * TP3_Ratio;

      if(trade.Sell(lotSize, _Symbol, 0, sl, tp3, "MultiMA Sell"))
      {
         entryPrice = price;
         currentSL = sl;
         currentTP1 = tp1;
         currentTP2 = tp2;
         currentTP3 = tp3;

         DrawTradeLines(price, sl, tp1, tp2, tp3, clrRed);
         SendAlert("SELL Signal - Price: " + DoubleToString(price, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS)));
      }
   }
}

//+------------------------------------------------------------------+
//| Calculate Position Size                                          |
//+------------------------------------------------------------------+
double CalculateLotSize()
{
   double lotSize = FixedLots;

   if(RiskBasedLots)
   {
      double balance = AccountInfoDouble(ACCOUNT_BALANCE);
      double riskAmount = balance * RiskPercent / 100.0;
      double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double stopLossPoints = MathAbs(entryPrice - currentSL) / SymbolInfoDouble(_Symbol, SYMBOL_POINT);

      if(stopLossPoints > 0 && tickValue > 0)
      {
         lotSize = NormalizeDouble(riskAmount / (stopLossPoints * tickValue), 2);
      }
   }

   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);

   return MathMin(MathMax(lotSize, minLot), MathMin(MaximumLots, maxLot));
}

//+------------------------------------------------------------------+
//| Manage Open Positions                                            |
//+------------------------------------------------------------------+
void ManagePositions()
{
   double currentPrice = (SymbolInfoDouble(_Symbol, SYMBOL_ASK) + SymbolInfoDouble(_Symbol, SYMBOL_BID)) / 2.0;
   ulong ticket = GetLastPositionTicket();

   if(ticket > 0 && PositionSelectByTicket(ticket))
   {
      double positionPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double currentPositionSL = PositionGetDouble(POSITION_SL);

      // Trailing stop logic
      if(Use_Trailing_Stop)
      {
         if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
         {
            double newSL = currentPrice - Trailing_Stop_Points * _Point;
            if(newSL > currentPositionSL && newSL > positionPrice)
            {
               trade.PositionModify(ticket, newSL, PositionGetDouble(POSITION_TP));
            }
         }
         else if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL)
         {
            double newSL = currentPrice + Trailing_Stop_Points * _Point;
            if(newSL < currentPositionSL && newSL < positionPrice)
            {
               trade.PositionModify(ticket, newSL, PositionGetDouble(POSITION_TP));
            }
         }
      }

      // Partial close logic
      double volume = PositionGetDouble(POSITION_VOLUME);
      ManagePartialClose(ticket, volume, positionPrice, currentPrice);
   }
}

//+------------------------------------------------------------------+
//| Manage Partial Position Closing                                  |
//+------------------------------------------------------------------+
void ManagePartialClose(ulong ticket, double volume, double openPrice, double currentPrice)
{
   if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
   {
      if(currentPrice >= currentTP1 && volume >= FixedLots * 0.4 && !CheckPartialCloseDone(ticket, "TP1"))
      {
         if(PositionClosePartial(ticket, FixedLots * 0.4))
         {
            SetPartialCloseDone(ticket, "TP1");
            SendAlert("Partial Close TP1 for ticket: " + IntegerToString(ticket));
         }
      }
   }
   else if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL)
   {
      if(currentPrice <= currentTP1 && volume >= FixedLots * 0.4 && !CheckPartialCloseDone(ticket, "TP1"))
      {
         if(PositionClosePartial(ticket, FixedLots * 0.4))
         {
            SetPartialCloseDone(ticket, "TP1");
            SendAlert("Partial Close TP1 for ticket: " + IntegerToString(ticket));
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Draw Trade Lines on Chart                                        |
//+------------------------------------------------------------------+
void DrawTradeLines(double entry, double sl, double tp1, double tp2, double tp3, color clr)
{
   string baseName = "Trade_" + IntegerToString(TimeCurrent());

   // Draw entry line
   CreateHorizontalLine(baseName + "_Entry", entry, clr, 2, STYLE_SOLID, "Entry");

   // Draw stop loss line
   CreateHorizontalLine(baseName + "_SL", sl, clrRed, 2, STYLE_DASH, "SL");

   // Draw take profit lines
   CreateHorizontalLine(baseName + "_TP1", tp1, clrBlue, 1, STYLE_DOT, "TP1");
   CreateHorizontalLine(baseName + "_TP2", tp2, clrBlue, 1, STYLE_DOT, "TP2");
   CreateHorizontalLine(baseName + "_TP3", tp3, clrBlue, 2, STYLE_DASH, "TP3");
}

//+------------------------------------------------------------------+
//| Create Horizontal Line                                           |
//+------------------------------------------------------------------+
void CreateHorizontalLine(string name, double price, color clr, int width, ENUM_LINE_STYLE style, string text = "")
{
   ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   if(text != "")
      ObjectSetString(0, name, OBJPROP_TEXT, text);
}

//+------------------------------------------------------------------+
//| Update Supply/Demand Zones                                       |
//+------------------------------------------------------------------+
void UpdateSupplyDemandZones()
{
   double highs[], lows[];
   ArraySetAsSeries(highs, true);
   ArraySetAsSeries(lows, true);

   CopyHigh(_Symbol, _Period, 0, 100, highs);
   CopyLow(_Symbol, _Period, 0, 100, lows);

   // Find swing highs and lows for supply/demand zones
   for(int i = 5; i < 90; i++)
   {
      if(IsSwingHigh(highs, i) && highs[i] != 0)
      {
         CreateSupplyZone(TimeCurrent() - i * PeriodSeconds(_Period), highs[i]);
      }

      if(IsSwingLow(lows, i) && lows[i] != 0)
      {
         CreateDemandZone(TimeCurrent() - i * PeriodSeconds(_Period), lows[i]);
      }
   }
}

//+------------------------------------------------------------------+
//| Check if bar is swing high                                       |
//+------------------------------------------------------------------+
bool IsSwingHigh(double &array[], int index)
{
   if(index < 2 || index > ArraySize(array)-3)
      return false;

   return array[index] > array[index-1] && array[index] > array[index-2] &&
          array[index] > array[index+1] && array[index] > array[index+2];
}

//+------------------------------------------------------------------+
//| Check if bar is swing low                                        |
//+------------------------------------------------------------------+
bool IsSwingLow(double &array[], int index)
{
   if(index < 2 || index > ArraySize(array)-3)
      return false;

   return array[index] < array[index-1] && array[index] < array[index-2] &&
          array[index] < array[index+1] && array[index] < array[index+2];
}

//+------------------------------------------------------------------+
//| Create Supply Zone                                               |
//+------------------------------------------------------------------+
void CreateSupplyZone(datetime startTime, double price)
{
   string name = "Supply_" + IntegerToString(TimeCurrent());
   CreateRect(name, startTime, price, startTime + PeriodSeconds(_Period) * 20,
              price - price * 0.02, clrRed, 1, STYLE_SOLID, true, clrRed, 30);
}

//+------------------------------------------------------------------+
//| Create Demand Zone                                               |
//+------------------------------------------------------------------+
void CreateDemandZone(datetime startTime, double price)
{
   string name = "Demand_" + IntegerToString(TimeCurrent());
   CreateRect(name, startTime, price, startTime + PeriodSeconds(_Period) * 20,
              price + price * 0.02, clrBlue, 1, STYLE_SOLID, true, clrBlue, 30);
}

//+------------------------------------------------------------------+
//| Create Rectangle Object                                          |
//+------------------------------------------------------------------+
void CreateRect(string name, datetime time1, double price1, datetime time2, double price2,
                color borderClr, int width, ENUM_LINE_STYLE style, bool fill, color fillClr, int fillAlpha)
{
   ObjectCreate(0, name, OBJ_RECTANGLE, 0, time1, price1, time2, price2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, borderClr);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_FILL, fill);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, fillClr);
}

//+------------------------------------------------------------------+
//| Create Information Panel                                         |
//+------------------------------------------------------------------+
void CreateInfoPanel()
{
   panelName = "InfoPanel_" + IntegerToString(ChartID());

   // Main panel background
   ObjectCreate(0, panelName, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, panelName, OBJPROP_XDISTANCE, 20);
   ObjectSetInteger(0, panelName, OBJPROP_YDISTANCE, 20);
   ObjectSetInteger(0, panelName, OBJPROP_XSIZE, 250);
   ObjectSetInteger(0, panelName, OBJPROP_YSIZE, 200);
   ObjectSetInteger(0, panelName, OBJPROP_BGCOLOR, clrWhiteSmoke);
   ObjectSetInteger(0, panelName, OBJPROP_BORDER_TYPE, 0);
   ObjectSetInteger(0, panelName, OBJPROP_BORDER_COLOR, clrGray);

   // Panel title
   CreatePanelLabel(panelName + "_Title", "MultiMA Expert Advisor", 30, 25, clrBlack, 12, true);

   // Information labels
   CreatePanelLabel(panelName + "_Signal", "Signal: None", 30, 50, clrBlack, 10, false);
   CreatePanelLabel(panelName + "_RSI", "RSI: --", 30, 70, clrBlack, 10, false);
   CreatePanelLabel(panelName + "_Profit", "Today P/L: 0.00", 30, 90, clrGreen, 10, false);
   CreatePanelLabel(panelName + "_Positions", "Positions: 0", 30, 110, clrBlue, 10, false);
   CreatePanelLabel(panelName + "_Balance", "Balance: 0.00", 30, 130, clrBlack, 10, false);
   CreatePanelLabel(panelName + "_Equity", "Equity: 0.00", 30, 150, clrBlack, 10, false);
}

//+------------------------------------------------------------------+
//| Create Panel Label                                               |
//+------------------------------------------------------------------+
void CreatePanelLabel(string name, string text, int x, int y, color clr, int fontSize = 10, bool bold = false)
{
   ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetString(0, name, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_BOLD, bold);
}

//+------------------------------------------------------------------+
//| Update Information Panel                                         |
//+------------------------------------------------------------------+
void UpdateInfoPanel()
{
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);

   string signalText = "Signal: " + GetSignalText(lastSignal);
   string rsiText = "RSI: " + (ArraySize(rsiBuffer) > 0 ? DoubleToString(rsiBuffer[0], 1) : "--");
   string profitText = "Today P/L: " + DoubleToString(dailyProfit, 2);
   string positionsText = "Positions: " + IntegerToString(activePositions);
   string balanceText = "Balance: " + DoubleToString(balance, 2);
   string equityText = "Equity: " + DoubleToString(equity, 2);

   ObjectSetString(0, panelName + "_Signal", OBJPROP_TEXT, signalText);
   ObjectSetString(0, panelName + "_RSI", OBJPROP_TEXT, rsiText);
   ObjectSetString(0, panelName + "_Profit", OBJPROP_TEXT, profitText);
   ObjectSetString(0, panelName + "_Positions", OBJPROP_TEXT, positionsText);
   ObjectSetString(0, panelName + "_Balance", OBJPROP_TEXT, balanceText);
   ObjectSetString(0, panelName + "_Equity", OBJPROP_TEXT, equityText);

   // Update colors based on conditions - استخدام القيم الرقمية بدلاً من الثوابت
   color profitColor = (dailyProfit >= 0) ? clrGreen : clrRed;
   color signalColor = clrBlack;

   if(lastSignal == SIGNAL_BUY)
      signalColor = clrGreen;
   else if(lastSignal == SIGNAL_SELL)
      signalColor = clrRed;

   // استخدام القيم الرقمية لخصائص الكائنات
   ObjectSetInteger(0, panelName + "_Profit", OBJPROP_COLOR, profitColor);
   ObjectSetInteger(0, panelName + "_Signal", OBJPROP_COLOR, signalColor);
}

//+------------------------------------------------------------------+
//| Get Signal Text                                                  |
//+------------------------------------------------------------------+
string GetSignalText(ENUM_TRADE_SIGNAL signal)
{
   switch(signal)
   {
      case SIGNAL_NONE: return "None";
      case SIGNAL_BUY: return "BUY";
      case SIGNAL_SELL: return "SELL";
   }
   return "Unknown";
}

//+------------------------------------------------------------------+
//| Send Alert                                                       |
//+------------------------------------------------------------------+
void SendAlert(string message)
{
   string fullMessage = StringFormat("[%s %s] %s", _Symbol, EnumToString(_Period), message);

   if(EnablePopUpAlerts)
      Alert(fullMessage);

   if(EnableEmailAlerts)
      SendMail("MT5 MultiMA Alert", fullMessage);

   if(EnableTelegramAlerts && TelegramBotToken != "" && TelegramChatID != "")
      SendTelegramMessage(fullMessage);

   lastAlertTime = TimeCurrent();
}

//+------------------------------------------------------------------+
//| Send Telegram Message                                            |
//+------------------------------------------------------------------+
void SendTelegramMessage(string message)
{
   string headers = "Content-Type: application/json\r\n";
   char postData[];
   string result_headers;
   uchar result_data[];

   string json = StringFormat("{\"chat_id\": \"%s\", \"text\": \"%s\", \"disable_notification\": false}",
                              TelegramChatID, message);

   int size = StringToCharArray(json, postData, 0, StringLen(json));

   // تحويل char[] إلى uchar[]
   uchar ucharData[];
   ArrayResize(ucharData, size);
   for(int i = 0; i < size; i++)
      ucharData[i] = (uchar)postData[i];

   int res = WebRequest("POST", "https://api.telegram.org/bot" + TelegramBotToken + "/sendMessage",
                        headers, 5000, ucharData, result_data, result_headers);

   if(res != 200)
   {
      string result_str = CharArrayToString(result_data);
      Print("Telegram send error: ", res, " - ", result_str);
   }
}

//+------------------------------------------------------------------+
//| Get Last Position Ticket                                         |
//+------------------------------------------------------------------+
ulong GetLastPositionTicket()
{
   ulong ticket = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      if(PositionGetTicket(i))
      {
         if(PositionGetInteger(POSITION_MAGIC) == trade.GetExpertMagicNumber())
         {
            ticket = PositionGetInteger(POSITION_TICKET);
         }
      }
   }
   return ticket;
}

//+------------------------------------------------------------------+
//| Check if Partial Close Was Done                                  |
//+------------------------------------------------------------------+
bool CheckPartialCloseDone(ulong ticket, string level)
{
   return ObjectFind(0, "Partial_" + IntegerToString(ticket) + "_" + level) >= 0;
}
//+------------------------------------------------------------------+
//| Set Partial Close Done Flag                                      |
//+------------------------------------------------------------------+
void SetPartialCloseDone(ulong ticket, string level)
{
   string name = "Partial_" + IntegerToString(ticket) + "_" + level;
   ObjectCreate(0, name, OBJ_LABEL, 0, TimeCurrent(), 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 10);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 50);
   ObjectSetString(0, name, OBJPROP_TEXT, "X");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 8);
}

//+------------------------------------------------------------------+
//| Trade Transaction Handler                                        |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                       const MqlTradeRequest &request,
                       const MqlTradeResult &result)
{
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
   {
      ENUM_DEAL_TYPE dealType = (ENUM_DEAL_TYPE)HistoryDealGetInteger(trans.deal, DEAL_TYPE);

      if(dealType == DEAL_ENTRY_BUY || dealType == DEAL_ENTRY_SELL)
      {
         activePositions = PositionsTotal();

         double profit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT);
         dailyProfit += profit;

         SendAlert("New position opened - Type: " + EnumToString(dealType) + " Profit: " + DoubleToString(profit, 2));
      }
   }
}

//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| Close Partial Position                                           |
//+------------------------------------------------------------------+
bool PositionClosePartial(ulong ticket, double volume)
{
   MqlTradeRequest request = {};
   MqlTradeResult result = {};

   request.action = TRADE_ACTION_DEAL;
   request.position = ticket;
   request.symbol = _Symbol;
   request.volume = NormalizeDouble(volume, 2);
   request.type = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   request.price = (request.type == ORDER_TYPE_SELL) ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   request.deviation = 10;
   request.magic = trade.GetExpertMagicNumber();

   if(OrderSend(request, result))
   {
      Print("Partial close executed: ", volume, " lots");
      return true;
   }
   else
   {
      Print("Partial close failed: ", GetLastError());
      return false;
   }
}
