//+------------------------------------------------------------------+
//|                                                   Dashboard.mqh  |
//|                              ダッシュボードUI描画                 |
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property link      ""
#property version   "1.00"

#include <Trade/PositionInfo.mqh>

//+------------------------------------------------------------------+
//| 色定義                                                            |
//+------------------------------------------------------------------+
#define CLR_BACKGROUND    C'30,30,35'
#define CLR_PANEL_HEADER  C'45,45,55'
#define CLR_TEXT_NORMAL   clrWhite
#define CLR_TEXT_DIM      clrGray
#define CLR_PROFIT        clrLime
#define CLR_LOSS          clrRed
#define CLR_BULLISH       clrDodgerBlue
#define CLR_BEARISH       clrOrangeRed
#define CLR_NEUTRAL       clrGray
#define CLR_VIX_OK        clrLime
#define CLR_VIX_WARN      clrOrange
#define CLR_VIX_DANGER    clrRed

//+------------------------------------------------------------------+
//| ポジションデータ構造体                                            |
//+------------------------------------------------------------------+
struct PositionData
{
   string            symbol;
   string            direction;
   double            lot;
   double            profit;
   double            sl;
   double            tp;
};

//+------------------------------------------------------------------+
//| ダッシュボードクラス                                              |
//+------------------------------------------------------------------+
class CDashboard
{
private:
   int               m_x;              // X座標
   int               m_y;              // Y座標
   int               m_width;          // 幅
   int               m_rowHeight;      // 行の高さ
   
   //--- データ
   double            m_vixValue;
   int               m_vixTrend;
   bool              m_vixFilterOK;
   
   string            m_currencies[8];
   double            m_strengths[8];
   
   int               m_pairCount;
   string            m_tradePairs[];
   
   PositionData      m_positions[];
   int               m_positionCount;
   
   //--- 統計
   int               m_totalTrades;
   double            m_winRate;
   double            m_profitFactor;
   double            m_totalProfit;
   double            m_todayProfit;
   
   //--- オブジェクト管理
   string            m_prefix;
   bool              m_initialized;      // 初期化済みフラグ
   datetime          m_lastUpdateTime;   // 最終更新時間
   
   CPositionInfo     m_posInfo;

public:
                     CDashboard(int x = 10, int y = 30);
                    ~CDashboard();
   
   void              Init(string &pairs[], int count);
   void              Draw();
   void              OnEvent(int id, long lparam, double dparam, string sparam);
   
   //--- データ設定
   void              SetVIXData(double value, int trend, bool filterOK);
   void              SetCurrencyStrength(string &currencies[], double &strengths[]);
   void              UpdatePositions(int magicNumber);
   void              UpdateTradeStats(int magicNumber);
   
private:
   void              CreateAllObjects();
   void              UpdateAllObjects();
   void              DrawHeader();
   void              DrawVIXPanel(int &yPos);
   void              DrawCurrencyStrengthPanel(int &yPos);
   void              DrawPositionPanel(int &yPos);
   void              DrawStatsPanel(int &yPos);
   
   void              CreateLabel(string name, int x, int y, string text, color clr, int fontSize = 9);
   void              UpdateLabel(string name, string text, color clr);
   void              CreateRectangle(string name, int x, int y, int width, int height, color bgColor);
   void              UpdateRectangle(string name, int width, color bgColor);
   void              DeleteAllObjects();
   string            TrendArrow(int trend);
   color             TrendColor(int trend);
};

//+------------------------------------------------------------------+
//| コンストラクタ                                                    |
//+------------------------------------------------------------------+
CDashboard::CDashboard(int x, int y)
{
   m_x = x;
   m_y = y;
   m_width = 280;
   m_rowHeight = 18;
   m_prefix = "Dashboard_";
   m_initialized = false;
   m_lastUpdateTime = 0;
   
   m_vixValue = 0;
   m_vixTrend = 0;
   m_vixFilterOK = true;
   m_pairCount = 0;
   m_positionCount = 0;
   m_totalTrades = 0;
   m_winRate = 0;
   m_profitFactor = 0;
   m_totalProfit = 0;
   m_todayProfit = 0;
   
   ArrayInitialize(m_strengths, 0);
}

//+------------------------------------------------------------------+
//| デストラクタ                                                      |
//+------------------------------------------------------------------+
CDashboard::~CDashboard()
{
   DeleteAllObjects();
}

//+------------------------------------------------------------------+
//| 初期化                                                            |
//+------------------------------------------------------------------+
void CDashboard::Init(string &pairs[], int count)
{
   m_pairCount = count;
   ArrayResize(m_tradePairs, count);
   
   for(int i = 0; i < count; i++)
   {
      m_tradePairs[i] = pairs[i];
   }
   
   //--- 通貨名初期化
   string currencies[8] = {"USD", "EUR", "GBP", "JPY", "AUD", "CAD", "NZD", "CHF"};
   ArrayCopy(m_currencies, currencies);
   
   //--- 初回オブジェクト作成
   CreateAllObjects();
   m_initialized = true;
}

//+------------------------------------------------------------------+
//| VIXデータの設定                                                   |
//+------------------------------------------------------------------+
void CDashboard::SetVIXData(double value, int trend, bool filterOK)
{
   m_vixValue = value;
   m_vixTrend = trend;
   m_vixFilterOK = filterOK;
}

//+------------------------------------------------------------------+
//| 通貨強弱データの設定                                              |
//+------------------------------------------------------------------+
void CDashboard::SetCurrencyStrength(string &currencies[], double &strengths[])
{
   ArrayCopy(m_currencies, currencies);
   ArrayCopy(m_strengths, strengths);
}

//+------------------------------------------------------------------+
//| ポジション情報の更新                                              |
//+------------------------------------------------------------------+
void CDashboard::UpdatePositions(int magicNumber)
{
   ArrayResize(m_positions, 0);
   m_positionCount = 0;
   
   for(int i = 0; i < PositionsTotal(); i++)
   {
      if(m_posInfo.SelectByIndex(i))
      {
         if(m_posInfo.Magic() == magicNumber)
         {
            int size = ArraySize(m_positions);
            ArrayResize(m_positions, size + 1);
            
            m_positions[size].symbol = m_posInfo.Symbol();
            m_positions[size].direction = (m_posInfo.PositionType() == POSITION_TYPE_BUY) ? "BUY" : "SELL";
            m_positions[size].lot = m_posInfo.Volume();
            m_positions[size].profit = m_posInfo.Profit();
            m_positions[size].sl = m_posInfo.StopLoss();
            m_positions[size].tp = m_posInfo.TakeProfit();
            
            m_positionCount++;
         }
      }
   }
}

//+------------------------------------------------------------------+
//| トレード統計の更新                                                |
//+------------------------------------------------------------------+
void CDashboard::UpdateTradeStats(int magicNumber)
{
   m_totalTrades = 0;
   m_totalProfit = 0;
   m_todayProfit = 0;
   double grossProfit = 0;
   double grossLoss = 0;
   int wins = 0;
   
   MqlDateTime today;
   TimeToStruct(TimeCurrent(), today);
   today.hour = 0;
   today.min = 0;
   today.sec = 0;
   datetime todayStart = StructToTime(today);
   
   HistorySelect(0, TimeCurrent());
   
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) == magicNumber)
      {
         ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT)
         {
            m_totalTrades++;
            double profit = HistoryDealGetDouble(ticket, DEAL_PROFIT);
            m_totalProfit += profit;
            
            if(profit > 0)
            {
               wins++;
               grossProfit += profit;
            }
            else
            {
               grossLoss += MathAbs(profit);
            }
            
            datetime dealTime = (datetime)HistoryDealGetInteger(ticket, DEAL_TIME);
            if(dealTime >= todayStart)
            {
               m_todayProfit += profit;
            }
         }
      }
   }
   
   m_winRate = (m_totalTrades > 0) ? (double)wins / m_totalTrades * 100.0 : 0;
   m_profitFactor = (grossLoss > 0) ? grossProfit / grossLoss : (grossProfit > 0 ? 999.99 : 0);
}

//+------------------------------------------------------------------+
//| 全オブジェクトを作成（初回のみ）                                  |
//+------------------------------------------------------------------+
void CDashboard::CreateAllObjects()
{
   int yPos = m_y;
   
   //--- 背景
   int totalHeight = 400;
   CreateRectangle(m_prefix + "BG", m_x, m_y, m_width, totalHeight, CLR_BACKGROUND);
   
   //--- ヘッダー
   CreateRectangle(m_prefix + "Header", m_x, m_y, m_width, 30, CLR_PANEL_HEADER);
   CreateLabel(m_prefix + "Title", m_x + 10, m_y + 5, "MC 5M MTF EA", clrWhite, 12);
   CreateLabel(m_prefix + "Time", m_x + m_width - 60, m_y + 8, "00:00", CLR_TEXT_DIM, 9);
   yPos += 35;
   
   //--- VIXパネル
   CreateLabel(m_prefix + "VIX_Label", m_x + 10, yPos, "VIX Status", CLR_TEXT_DIM, 8);
   yPos += 15;
   CreateLabel(m_prefix + "VIX_Value", m_x + 10, yPos, "VIX: 0.00", CLR_TEXT_NORMAL, 10);
   CreateLabel(m_prefix + "VIX_Trend", m_x + 100, yPos, "-", CLR_NEUTRAL, 10);
   CreateLabel(m_prefix + "VIX_Filter", m_x + 150, yPos, "[OK]", CLR_VIX_OK, 9);
   yPos += 30;
   
   //--- 通貨強弱パネル
   CreateLabel(m_prefix + "CS_Label", m_x + 10, yPos, "Currency Strength", CLR_TEXT_DIM, 8);
   yPos += 15;
   
   for(int i = 0; i < 8; i++)
   {
      CreateLabel(m_prefix + "CS_Ccy_" + IntegerToString(i), m_x + 10, yPos, "---", CLR_TEXT_NORMAL, 9);
      CreateRectangle(m_prefix + "CS_Bar_" + IntegerToString(i), m_x + 45, yPos + 2, 1, 12, CLR_BULLISH);
      CreateLabel(m_prefix + "CS_Val_" + IntegerToString(i), m_x + 175, yPos, "0.0", CLR_TEXT_DIM, 8);
      yPos += 16;
   }
   yPos += 10;
   
   //--- ポジションパネル
   CreateLabel(m_prefix + "Pos_Label", m_x + 10, yPos, "Positions (0)", CLR_TEXT_DIM, 8);
   yPos += 15;
   CreateLabel(m_prefix + "Pos_None", m_x + 10, yPos, "No open positions", CLR_TEXT_DIM, 9);
   
   for(int i = 0; i < 5; i++)
   {
      CreateLabel(m_prefix + "Pos_Sym_" + IntegerToString(i), m_x + 10, yPos + (i * 14), "", CLR_TEXT_NORMAL, 8);
      CreateLabel(m_prefix + "Pos_Dir_" + IntegerToString(i), m_x + 65, yPos + (i * 14), "", CLR_BULLISH, 8);
      CreateLabel(m_prefix + "Pos_Lot_" + IntegerToString(i), m_x + 105, yPos + (i * 14), "", CLR_TEXT_DIM, 8);
      CreateLabel(m_prefix + "Pos_PL_" + IntegerToString(i), m_x + 150, yPos + (i * 14), "", CLR_PROFIT, 8);
   }
   yPos += 80;
   
   //--- 統計パネル
   CreateLabel(m_prefix + "Stats_Label", m_x + 10, yPos, "Trade Statistics", CLR_TEXT_DIM, 8);
   yPos += 15;
   CreateLabel(m_prefix + "Stats_Trades", m_x + 10, yPos, "Trades: 0", CLR_TEXT_NORMAL, 9);
   yPos += 16;
   CreateLabel(m_prefix + "Stats_WinRate", m_x + 10, yPos, "Win Rate: 0.0%", CLR_TEXT_NORMAL, 9);
   yPos += 16;
   CreateLabel(m_prefix + "Stats_PF", m_x + 10, yPos, "PF: 0.00", CLR_TEXT_NORMAL, 9);
   yPos += 16;
   CreateLabel(m_prefix + "Stats_Total", m_x + 10, yPos, "Total P/L: +0.00", CLR_PROFIT, 9);
   yPos += 16;
   CreateLabel(m_prefix + "Stats_Today", m_x + 10, yPos, "Today P/L: +0.00", CLR_PROFIT, 9);
}

//+------------------------------------------------------------------+
//| 描画（オブジェクトを更新のみ）                                    |
//+------------------------------------------------------------------+
void CDashboard::Draw()
{
   if(!m_initialized)
   {
      CreateAllObjects();
      m_initialized = true;
   }
   
   //--- 更新間隔をチェック（500ms以上経過していれば更新）
   datetime currentTime = TimeCurrent();
   
   UpdateAllObjects();
   m_lastUpdateTime = currentTime;
}

//+------------------------------------------------------------------+
//| 全オブジェクトを更新                                              |
//+------------------------------------------------------------------+
void CDashboard::UpdateAllObjects()
{
   int yPos = m_y;
   
   //--- 時刻更新
   string timeStr = TimeToString(TimeCurrent(), TIME_MINUTES);
   UpdateLabel(m_prefix + "Time", timeStr, CLR_TEXT_DIM);
   yPos += 35;
   
   //--- VIXパネル更新
   yPos += 15;
   string vixStr = DoubleToString(m_vixValue, 2);
   UpdateLabel(m_prefix + "VIX_Value", "VIX: " + vixStr, CLR_TEXT_NORMAL);
   UpdateLabel(m_prefix + "VIX_Trend", TrendArrow(m_vixTrend), TrendColor(m_vixTrend));
   string filterStr = m_vixFilterOK ? "OK" : "WARN";
   color filterClr = m_vixFilterOK ? CLR_VIX_OK : CLR_VIX_WARN;
   UpdateLabel(m_prefix + "VIX_Filter", "[" + filterStr + "]", filterClr);
   yPos += 30;
   
   //--- 通貨強弱パネル更新
   yPos += 15;
   
   //--- 強さでソート
   string sortedCcy[8];
   double sortedStr[8];
   ArrayCopy(sortedCcy, m_currencies);
   ArrayCopy(sortedStr, m_strengths);
   
   for(int i = 0; i < 7; i++)
   {
      for(int j = i + 1; j < 8; j++)
      {
         if(sortedStr[j] > sortedStr[i])
         {
            double tempStr = sortedStr[i];
            string tempCcy = sortedCcy[i];
            sortedStr[i] = sortedStr[j];
            sortedCcy[i] = sortedCcy[j];
            sortedStr[j] = tempStr;
            sortedCcy[j] = tempCcy;
         }
      }
   }
   
   int barMaxWidth = 120;
   double maxStrength = 10.0;
   
   for(int i = 0; i < 8; i++)
   {
      UpdateLabel(m_prefix + "CS_Ccy_" + IntegerToString(i), sortedCcy[i], CLR_TEXT_NORMAL);
      
      double strength = MathAbs(sortedStr[i]);
      int barWidth = (int)(strength / maxStrength * barMaxWidth);
      barWidth = MathMax(1, MathMin(barWidth, barMaxWidth));
      
      color barColor = (sortedStr[i] >= 0) ? CLR_BULLISH : CLR_BEARISH;
      UpdateRectangle(m_prefix + "CS_Bar_" + IntegerToString(i), barWidth, barColor);
      
      string strVal = DoubleToString(sortedStr[i], 1);
      UpdateLabel(m_prefix + "CS_Val_" + IntegerToString(i), strVal, CLR_TEXT_DIM);
      
      yPos += 16;
   }
   yPos += 10;
   
   //--- ポジションパネル更新
   UpdateLabel(m_prefix + "Pos_Label", StringFormat("Positions (%d)", m_positionCount), CLR_TEXT_DIM);
   yPos += 15;
   
   if(m_positionCount == 0)
   {
      UpdateLabel(m_prefix + "Pos_None", "No open positions", CLR_TEXT_DIM);
   }
   else
   {
      UpdateLabel(m_prefix + "Pos_None", "", CLR_TEXT_DIM);
   }
   
   for(int i = 0; i < 5; i++)
   {
      if(i < m_positionCount)
      {
         string shortSymbol = StringSubstr(m_positions[i].symbol, 0, 6);
         color dirColor = (m_positions[i].direction == "BUY") ? CLR_BULLISH : CLR_BEARISH;
         color profitColor = (m_positions[i].profit >= 0) ? CLR_PROFIT : CLR_LOSS;
         string profitStr = (m_positions[i].profit >= 0 ? "+" : "") + DoubleToString(m_positions[i].profit, 2);
         
         UpdateLabel(m_prefix + "Pos_Sym_" + IntegerToString(i), shortSymbol, CLR_TEXT_NORMAL);
         UpdateLabel(m_prefix + "Pos_Dir_" + IntegerToString(i), m_positions[i].direction, dirColor);
         UpdateLabel(m_prefix + "Pos_Lot_" + IntegerToString(i), DoubleToString(m_positions[i].lot, 2), CLR_TEXT_DIM);
         UpdateLabel(m_prefix + "Pos_PL_" + IntegerToString(i), profitStr, profitColor);
      }
      else
      {
         UpdateLabel(m_prefix + "Pos_Sym_" + IntegerToString(i), "", CLR_TEXT_NORMAL);
         UpdateLabel(m_prefix + "Pos_Dir_" + IntegerToString(i), "", CLR_BULLISH);
         UpdateLabel(m_prefix + "Pos_Lot_" + IntegerToString(i), "", CLR_TEXT_DIM);
         UpdateLabel(m_prefix + "Pos_PL_" + IntegerToString(i), "", CLR_PROFIT);
      }
   }
   yPos += 80;
   
   //--- 統計パネル更新
   yPos += 15;
   UpdateLabel(m_prefix + "Stats_Trades", StringFormat("Trades: %d", m_totalTrades), CLR_TEXT_NORMAL);
   UpdateLabel(m_prefix + "Stats_WinRate", StringFormat("Win Rate: %.1f%%", m_winRate), CLR_TEXT_NORMAL);
   UpdateLabel(m_prefix + "Stats_PF", StringFormat("PF: %.2f", m_profitFactor), CLR_TEXT_NORMAL);
   
   color totalColor = (m_totalProfit >= 0) ? CLR_PROFIT : CLR_LOSS;
   string totalStr = (m_totalProfit >= 0 ? "+" : "") + DoubleToString(m_totalProfit, 2);
   UpdateLabel(m_prefix + "Stats_Total", "Total P/L: " + totalStr, totalColor);
   
   color todayColor = (m_todayProfit >= 0) ? CLR_PROFIT : CLR_LOSS;
   string todayStr = (m_todayProfit >= 0 ? "+" : "") + DoubleToString(m_todayProfit, 2);
   UpdateLabel(m_prefix + "Stats_Today", "Today P/L: " + todayStr, todayColor);
}

//+------------------------------------------------------------------+
//| ラベルの作成                                                      |
//+------------------------------------------------------------------+
void CDashboard::CreateLabel(string name, int x, int y, string text, color clr, int fontSize)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//+------------------------------------------------------------------+
//| ラベルの更新（テキストと色のみ）                                  |
//+------------------------------------------------------------------+
void CDashboard::UpdateLabel(string name, string text, color clr)
{
   if(ObjectFind(0, name) >= 0)
   {
      ObjectSetString(0, name, OBJPROP_TEXT, text);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   }
}

//+------------------------------------------------------------------+
//| 矩形の作成                                                        |
//+------------------------------------------------------------------+
void CDashboard::CreateRectangle(string name, int x, int y, int width, int height, color bgColor)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, width);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, height);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bgColor);
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, bgColor);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//+------------------------------------------------------------------+
//| 矩形の更新（幅と色のみ）                                          |
//+------------------------------------------------------------------+
void CDashboard::UpdateRectangle(string name, int width, color bgColor)
{
   if(ObjectFind(0, name) >= 0)
   {
      ObjectSetInteger(0, name, OBJPROP_XSIZE, width);
      ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bgColor);
      ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, bgColor);
   }
}

//+------------------------------------------------------------------+
//| 全オブジェクトの削除                                              |
//+------------------------------------------------------------------+
void CDashboard::DeleteAllObjects()
{
   ObjectsDeleteAll(0, m_prefix);
   m_initialized = false;
}

//+------------------------------------------------------------------+
//| トレンド矢印                                                      |
//+------------------------------------------------------------------+
string CDashboard::TrendArrow(int trend)
{
   if(trend > 0) return CharToString(233);       // ↑
   else if(trend < 0) return CharToString(234);  // ↓
   else return CharToString(232);                 // →
}

//+------------------------------------------------------------------+
//| トレンド色                                                        |
//+------------------------------------------------------------------+
color CDashboard::TrendColor(int trend)
{
   if(trend > 0) return CLR_BULLISH;
   else if(trend < 0) return CLR_BEARISH;
   else return CLR_NEUTRAL;
}

//+------------------------------------------------------------------+
//| イベントハンドラ                                                  |
//+------------------------------------------------------------------+
void CDashboard::OnEvent(int id, long lparam, double dparam, string sparam)
{
   //--- 将来的な拡張用（ボタンクリックなど）
}
//+------------------------------------------------------------------+
