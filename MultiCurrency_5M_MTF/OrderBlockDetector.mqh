//+------------------------------------------------------------------+
//|                                         OrderBlockDetector.mqh   |
//|                              オーダーブロック（供給需要ゾーン）検出|
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property link      ""
#property version   "1.00"

//+------------------------------------------------------------------+
//| オーダーブロック構造体                                            |
//+------------------------------------------------------------------+
struct OrderBlock
{
   datetime          time;           // 形成時間
   double            highPrice;      // 高値
   double            lowPrice;       // 安値
   int               direction;      // 1=Bullish OB（需要）, -1=Bearish OB（供給）
   bool              isActive;       // アクティブかどうか
   bool              isTested;       // テスト済みかどうか
   int               barIndex;       // バーインデックス
};

//+------------------------------------------------------------------+
//| オーダーブロック検出クラス                                        |
//+------------------------------------------------------------------+
class COrderBlockDetector
{
private:
   string            m_symbol;        // シンボル
   ENUM_TIMEFRAMES   m_timeframe;     // タイムフレーム
   int               m_lookback;      // 検出期間
   
   //--- オーダーブロックリスト
   OrderBlock        m_orderBlocks[];
   int               m_maxBlocks;     // 最大保持数
   
   //--- 価格データ
   double            m_opens[];
   double            m_highs[];
   double            m_lows[];
   double            m_closes[];
   datetime          m_times[];
   
   //--- 最新シグナル
   int               m_lastSignal;
   datetime          m_lastSignalTime;

public:
                     COrderBlockDetector(string symbol, int lookback = 50, ENUM_TIMEFRAMES tf = PERIOD_M5);
                    ~COrderBlockDetector();
   
   bool              Init();
   void              Update();
   int               GetSignal();
   void              DrawOrderBlocks();
   
private:
   void              DetectOrderBlocks();
   bool              IsImpulsiveMove(int startBar, int endBar, int direction);
   void              AddOrderBlock(datetime time, double high, double low, int direction, int barIndex);
   void              CheckOrderBlockTests();
   bool              IsCandleBullish(int index);
   bool              IsCandleBearish(int index);
   double            GetCandleBody(int index);
};

//+------------------------------------------------------------------+
//| コンストラクタ                                                    |
//+------------------------------------------------------------------+
COrderBlockDetector::COrderBlockDetector(string symbol, int lookback, ENUM_TIMEFRAMES tf)
{
   m_symbol = symbol;
   m_timeframe = tf;
   m_lookback = lookback;
   m_maxBlocks = 10;
   m_lastSignal = 0;
   m_lastSignalTime = 0;
   
   ArrayResize(m_orderBlocks, 0);
}

//+------------------------------------------------------------------+
//| デストラクタ                                                      |
//+------------------------------------------------------------------+
COrderBlockDetector::~COrderBlockDetector()
{
   ArrayFree(m_orderBlocks);
   ArrayFree(m_opens);
   ArrayFree(m_highs);
   ArrayFree(m_lows);
   ArrayFree(m_closes);
   ArrayFree(m_times);
   
   //--- オブジェクトのクリア
   ObjectsDeleteAll(0, "OB_" + m_symbol);
}

//+------------------------------------------------------------------+
//| 初期化                                                            |
//+------------------------------------------------------------------+
bool COrderBlockDetector::Init()
{
   if(!SymbolSelect(m_symbol, true))
   {
      PrintFormat("OrderBlockDetector: Symbol %s not found", m_symbol);
      return false;
   }
   
   Update();
   return true;
}

//+------------------------------------------------------------------+
//| 更新                                                              |
//+------------------------------------------------------------------+
void COrderBlockDetector::Update()
{
   ArraySetAsSeries(m_opens, true);
   ArraySetAsSeries(m_highs, true);
   ArraySetAsSeries(m_lows, true);
   ArraySetAsSeries(m_closes, true);
   ArraySetAsSeries(m_times, true);
   
   int barsNeeded = m_lookback + 10;
   
   if(CopyOpen(m_symbol, m_timeframe, 0, barsNeeded, m_opens) < barsNeeded) return;
   if(CopyHigh(m_symbol, m_timeframe, 0, barsNeeded, m_highs) < barsNeeded) return;
   if(CopyLow(m_symbol, m_timeframe, 0, barsNeeded, m_lows) < barsNeeded) return;
   if(CopyClose(m_symbol, m_timeframe, 0, barsNeeded, m_closes) < barsNeeded) return;
   if(CopyTime(m_symbol, m_timeframe, 0, barsNeeded, m_times) < barsNeeded) return;
   
   //--- オーダーブロックの検出
   DetectOrderBlocks();
   
   //--- OBへのテストをチェック
   CheckOrderBlockTests();
}

//+------------------------------------------------------------------+
//| オーダーブロックの検出                                            |
//+------------------------------------------------------------------+
void COrderBlockDetector::DetectOrderBlocks()
{
   //--- インパルシブな動きの起点を探す
   for(int i = 3; i < m_lookback; i++)
   {
      //--- Bullish Order Block（需要ゾーン）の検出
      //--- 条件：大きな上昇の前の最後の陰線
      if(IsCandleBearish(i) && IsImpulsiveMove(i, i - 3, 1))
      {
         //--- 既存のOBと重複チェック
         bool exists = false;
         for(int j = 0; j < ArraySize(m_orderBlocks); j++)
         {
            if(m_orderBlocks[j].direction == 1 && 
               MathAbs(m_orderBlocks[j].lowPrice - m_lows[i]) < m_lows[i] * 0.0001)
            {
               exists = true;
               break;
            }
         }
         
         if(!exists)
         {
            AddOrderBlock(m_times[i], m_highs[i], m_lows[i], 1, i);
         }
      }
      
      //--- Bearish Order Block（供給ゾーン）の検出
      //--- 条件：大きな下降の前の最後の陽線
      if(IsCandleBullish(i) && IsImpulsiveMove(i, i - 3, -1))
      {
         //--- 既存のOBと重複チェック
         bool exists = false;
         for(int j = 0; j < ArraySize(m_orderBlocks); j++)
         {
            if(m_orderBlocks[j].direction == -1 && 
               MathAbs(m_orderBlocks[j].highPrice - m_highs[i]) < m_highs[i] * 0.0001)
            {
               exists = true;
               break;
            }
         }
         
         if(!exists)
         {
            AddOrderBlock(m_times[i], m_highs[i], m_lows[i], -1, i);
         }
      }
   }
}

//+------------------------------------------------------------------+
//| インパルシブな動きかどうかを判定                                  |
//+------------------------------------------------------------------+
bool COrderBlockDetector::IsImpulsiveMove(int startBar, int endBar, int direction)
{
   if(endBar < 0) return false;
   
   //--- 平均的なローソク足のサイズを計算
   double avgBody = 0;
   for(int i = startBar; i < startBar + 10 && i < ArraySize(m_closes); i++)
   {
      avgBody += GetCandleBody(i);
   }
   avgBody /= 10;
   
   //--- インパルシブな動きの判定
   double totalMove = 0;
   int consecutiveCount = 0;
   
   for(int i = startBar - 1; i >= endBar; i--)
   {
      double body = GetCandleBody(i);
      
      if(direction > 0)
      {
         //--- 上昇方向
         if(IsCandleBullish(i) && body > avgBody * 1.5)
         {
            totalMove += body;
            consecutiveCount++;
         }
      }
      else
      {
         //--- 下降方向
         if(IsCandleBearish(i) && body > avgBody * 1.5)
         {
            totalMove += body;
            consecutiveCount++;
         }
      }
   }
   
   //--- 2本以上の大きなローソク足があればインパルシブと判定
   return (consecutiveCount >= 2 && totalMove > avgBody * 3);
}

//+------------------------------------------------------------------+
//| オーダーブロックの追加                                            |
//+------------------------------------------------------------------+
void COrderBlockDetector::AddOrderBlock(datetime time, double high, double low, int direction, int barIndex)
{
   int size = ArraySize(m_orderBlocks);
   ArrayResize(m_orderBlocks, size + 1);
   
   m_orderBlocks[size].time = time;
   m_orderBlocks[size].highPrice = high;
   m_orderBlocks[size].lowPrice = low;
   m_orderBlocks[size].direction = direction;
   m_orderBlocks[size].isActive = true;
   m_orderBlocks[size].isTested = false;
   m_orderBlocks[size].barIndex = barIndex;
   
   //--- 最大数を超えたら古いものを削除
   if(ArraySize(m_orderBlocks) > m_maxBlocks)
   {
      for(int i = 0; i < ArraySize(m_orderBlocks) - 1; i++)
      {
         m_orderBlocks[i] = m_orderBlocks[i + 1];
      }
      ArrayResize(m_orderBlocks, m_maxBlocks);
   }
}

//+------------------------------------------------------------------+
//| OBへのテストをチェック                                            |
//+------------------------------------------------------------------+
void COrderBlockDetector::CheckOrderBlockTests()
{
   m_lastSignal = 0;
   
   double currentPrice = m_closes[0];
   double currentLow = m_lows[0];
   double currentHigh = m_highs[0];
   
   for(int i = 0; i < ArraySize(m_orderBlocks); i++)
   {
      if(!m_orderBlocks[i].isActive) continue;
      
      if(m_orderBlocks[i].direction == 1)
      {
         //--- Bullish OB（需要ゾーン）
         //--- 価格がゾーンに戻ってきた
         if(currentLow <= m_orderBlocks[i].highPrice && currentLow >= m_orderBlocks[i].lowPrice)
         {
            if(!m_orderBlocks[i].isTested)
            {
               m_lastSignal = 1;  // Buy シグナル
               m_lastSignalTime = m_times[0];
               m_orderBlocks[i].isTested = true;
            }
         }
         
         //--- ゾーンを完全に下抜けしたら無効化
         if(currentPrice < m_orderBlocks[i].lowPrice)
         {
            m_orderBlocks[i].isActive = false;
         }
      }
      else
      {
         //--- Bearish OB（供給ゾーン）
         //--- 価格がゾーンに戻ってきた
         if(currentHigh >= m_orderBlocks[i].lowPrice && currentHigh <= m_orderBlocks[i].highPrice)
         {
            if(!m_orderBlocks[i].isTested)
            {
               m_lastSignal = -1;  // Sell シグナル
               m_lastSignalTime = m_times[0];
               m_orderBlocks[i].isTested = true;
            }
         }
         
         //--- ゾーンを完全に上抜けしたら無効化
         if(currentPrice > m_orderBlocks[i].highPrice)
         {
            m_orderBlocks[i].isActive = false;
         }
      }
   }
}

//+------------------------------------------------------------------+
//| シグナルの取得                                                    |
//+------------------------------------------------------------------+
int COrderBlockDetector::GetSignal()
{
   //--- シグナルが最新バーで発生したかチェック
   if(m_lastSignalTime != m_times[0]) return 0;
   
   return m_lastSignal;
}

//+------------------------------------------------------------------+
//| 陽線かどうか                                                      |
//+------------------------------------------------------------------+
bool COrderBlockDetector::IsCandleBullish(int index)
{
   return (m_closes[index] > m_opens[index]);
}

//+------------------------------------------------------------------+
//| 陰線かどうか                                                      |
//+------------------------------------------------------------------+
bool COrderBlockDetector::IsCandleBearish(int index)
{
   return (m_closes[index] < m_opens[index]);
}

//+------------------------------------------------------------------+
//| ローソク足のボディサイズを取得                                    |
//+------------------------------------------------------------------+
double COrderBlockDetector::GetCandleBody(int index)
{
   return MathAbs(m_closes[index] - m_opens[index]);
}

//+------------------------------------------------------------------+
//| オーダーブロックの描画                                            |
//+------------------------------------------------------------------+
void COrderBlockDetector::DrawOrderBlocks()
{
   for(int i = 0; i < ArraySize(m_orderBlocks); i++)
   {
      if(!m_orderBlocks[i].isActive) continue;
      
      string objName = StringFormat("OB_%s_%d", m_symbol, i);
      
      //--- 既存のオブジェクトを削除
      ObjectDelete(0, objName);
      
      //--- 矩形を描画
      color obColor = (m_orderBlocks[i].direction > 0) ? clrDodgerBlue : clrOrangeRed;
      
      ObjectCreate(0, objName, OBJ_RECTANGLE, 0,
                   m_orderBlocks[i].time, m_orderBlocks[i].highPrice,
                   m_times[0], m_orderBlocks[i].lowPrice);
      ObjectSetInteger(0, objName, OBJPROP_COLOR, obColor);
      ObjectSetInteger(0, objName, OBJPROP_FILL, true);
      ObjectSetInteger(0, objName, OBJPROP_BACK, true);
      ObjectSetInteger(0, objName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, objName, OBJPROP_HIDDEN, true);
   }
}
//+------------------------------------------------------------------+

