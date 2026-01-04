"""
MT5からデータを取得して前処理するスクリプト
30分先予測用の特徴量を生成
"""

import MetaTrader5 as mt5
import pandas as pd
import numpy as np
from datetime import datetime, timedelta
import os
from typing import List, Tuple, Optional

# 設定
SYMBOLS = [
    "EURUSD", "GBPUSD", "USDJPY", "USDCHF", "AUDUSD", "USDCAD", "NZDUSD",
    "EURJPY", "GBPJPY", "AUDJPY", "CADJPY",
    "EURGBP", "AUDNZD", "GBPAUD", "EURAUD"
]

TIMEFRAME = mt5.TIMEFRAME_M5
PREDICTION_BARS = 6  # 30分先 = 5分 x 6本


def init_mt5() -> bool:
    """MT5を初期化"""
    if not mt5.initialize():
        print(f"MT5 initialization failed: {mt5.last_error()}")
        return False
    print(f"MT5 initialized: {mt5.terminal_info()}")
    return True


def shutdown_mt5():
    """MT5をシャットダウン"""
    mt5.shutdown()


def get_ohlcv_data(symbol: str, start_date: datetime, end_date: datetime) -> Optional[pd.DataFrame]:
    """
    指定期間のOHLCVデータを取得
    """
    rates = mt5.copy_rates_range(symbol, TIMEFRAME, start_date, end_date)
    
    if rates is None or len(rates) == 0:
        print(f"Failed to get data for {symbol}")
        return None
    
    df = pd.DataFrame(rates)
    df['time'] = pd.to_datetime(df['time'], unit='s')
    df.set_index('time', inplace=True)
    
    # カラム名をリネーム
    df.rename(columns={
        'open': 'Open',
        'high': 'High',
        'low': 'Low',
        'close': 'Close',
        'tick_volume': 'Volume'
    }, inplace=True)
    
    return df[['Open', 'High', 'Low', 'Close', 'Volume']]


def calculate_features(df: pd.DataFrame) -> pd.DataFrame:
    """
    プライスアクションベースの特徴量を計算
    インジケーターを使わず、価格構造に基づく特徴量
    """
    features = pd.DataFrame(index=df.index)
    
    # === 基本価格特徴量 ===
    # リターン（変化率）
    features['return_1'] = df['Close'].pct_change(1)
    features['return_3'] = df['Close'].pct_change(3)
    features['return_6'] = df['Close'].pct_change(6)
    features['return_12'] = df['Close'].pct_change(12)
    
    # ボラティリティ（標準偏差）
    features['volatility_6'] = df['Close'].rolling(6).std() / df['Close']
    features['volatility_12'] = df['Close'].rolling(12).std() / df['Close']
    features['volatility_24'] = df['Close'].rolling(24).std() / df['Close']
    
    # === ローソク足パターン ===
    # ボディサイズ
    features['body_size'] = (df['Close'] - df['Open']).abs() / df['Open']
    features['body_direction'] = np.sign(df['Close'] - df['Open'])
    
    # 上ヒゲ・下ヒゲ
    features['upper_wick'] = (df['High'] - df[['Open', 'Close']].max(axis=1)) / df['Open']
    features['lower_wick'] = (df[['Open', 'Close']].min(axis=1) - df['Low']) / df['Open']
    
    # レンジ
    features['range'] = (df['High'] - df['Low']) / df['Open']
    features['range_ma_ratio'] = features['range'] / features['range'].rolling(12).mean()
    
    # === 価格構造 ===
    # 高値・安値からの距離
    features['dist_from_high_6'] = (df['High'].rolling(6).max() - df['Close']) / df['Close']
    features['dist_from_low_6'] = (df['Close'] - df['Low'].rolling(6).min()) / df['Close']
    features['dist_from_high_12'] = (df['High'].rolling(12).max() - df['Close']) / df['Close']
    features['dist_from_low_12'] = (df['Close'] - df['Low'].rolling(12).min()) / df['Close']
    
    # 高値更新・安値更新
    features['new_high_6'] = (df['High'] >= df['High'].rolling(6).max()).astype(int)
    features['new_low_6'] = (df['Low'] <= df['Low'].rolling(6).min()).astype(int)
    
    # === トレンド特徴量 ===
    # 価格の位置（レンジ内での位置）
    rolling_high = df['High'].rolling(24).max()
    rolling_low = df['Low'].rolling(24).min()
    features['price_position'] = (df['Close'] - rolling_low) / (rolling_high - rolling_low + 1e-10)
    
    # モメンタム
    features['momentum_6'] = df['Close'] - df['Close'].shift(6)
    features['momentum_12'] = df['Close'] - df['Close'].shift(12)
    
    # 加速度（モメンタムの変化）
    features['acceleration'] = features['momentum_6'] - features['momentum_6'].shift(6)
    
    # === ボリューム特徴量 ===
    features['volume_ratio'] = df['Volume'] / df['Volume'].rolling(12).mean()
    features['volume_trend'] = df['Volume'].rolling(6).mean() / df['Volume'].rolling(12).mean()
    
    # === 時間特徴量 ===
    features['hour'] = df.index.hour
    features['day_of_week'] = df.index.dayofweek
    features['is_london'] = ((features['hour'] >= 8) & (features['hour'] <= 16)).astype(int)
    features['is_ny'] = ((features['hour'] >= 13) & (features['hour'] <= 21)).astype(int)
    features['is_overlap'] = ((features['hour'] >= 13) & (features['hour'] <= 16)).astype(int)
    
    # 時間を正弦・余弦に変換（周期性を捉える）
    features['hour_sin'] = np.sin(2 * np.pi * features['hour'] / 24)
    features['hour_cos'] = np.cos(2 * np.pi * features['hour'] / 24)
    features['dow_sin'] = np.sin(2 * np.pi * features['day_of_week'] / 7)
    features['dow_cos'] = np.cos(2 * np.pi * features['day_of_week'] / 7)
    
    # 不要になった列を削除
    features.drop(['hour', 'day_of_week'], axis=1, inplace=True)
    
    return features


def create_target(df: pd.DataFrame, prediction_bars: int = 6) -> pd.Series:
    """
    30分後（6本後）の価格方向を予測
    1 = 上昇, 0 = 下降
    """
    future_return = df['Close'].shift(-prediction_bars) / df['Close'] - 1
    target = (future_return > 0).astype(int)
    return target


def prepare_sequences(features: np.ndarray, target: np.ndarray, 
                      sequence_length: int = 12) -> Tuple[np.ndarray, np.ndarray]:
    """
    LSTMの入力用にシーケンスデータを作成
    過去12本（1時間分）のデータで30分先を予測
    """
    X, y = [], []
    
    for i in range(sequence_length, len(features) - PREDICTION_BARS):
        X.append(features[i - sequence_length:i])
        y.append(target[i])
    
    return np.array(X), np.array(y)


def collect_and_process_data(symbols: List[str], 
                             start_date: datetime, 
                             end_date: datetime,
                             sequence_length: int = 12) -> Tuple[np.ndarray, np.ndarray, List[str]]:
    """
    複数シンボルのデータを収集・処理
    """
    all_X = []
    all_y = []
    feature_names = None
    
    for symbol in symbols:
        print(f"Processing {symbol}...")
        
        # OHLCVデータ取得
        df = get_ohlcv_data(symbol, start_date, end_date)
        if df is None or len(df) < 100:
            print(f"Skipping {symbol}: insufficient data")
            continue
        
        # 特徴量計算
        features = calculate_features(df)
        
        # ターゲット作成
        target = create_target(df, PREDICTION_BARS)
        
        # NaN削除
        valid_idx = features.dropna().index.intersection(target.dropna().index)
        features = features.loc[valid_idx]
        target = target.loc[valid_idx]
        
        if feature_names is None:
            feature_names = features.columns.tolist()
        
        # シーケンス作成
        X, y = prepare_sequences(features.values, target.values, sequence_length)
        
        if len(X) > 0:
            all_X.append(X)
            all_y.append(y)
            print(f"  {symbol}: {len(X)} samples")
    
    if len(all_X) == 0:
        return np.array([]), np.array([]), []
    
    X_combined = np.vstack(all_X)
    y_combined = np.hstack(all_y)
    
    print(f"\nTotal samples: {len(X_combined)}")
    print(f"Feature count: {X_combined.shape[2]}")
    print(f"Sequence length: {X_combined.shape[1]}")
    print(f"Class distribution: {np.mean(y_combined):.2%} positive")
    
    return X_combined, y_combined, feature_names


def save_data(X: np.ndarray, y: np.ndarray, 
              feature_names: List[str], 
              output_dir: str = "data"):
    """データを保存"""
    os.makedirs(output_dir, exist_ok=True)
    
    np.save(os.path.join(output_dir, "X_train.npy"), X)
    np.save(os.path.join(output_dir, "y_train.npy"), y)
    
    with open(os.path.join(output_dir, "feature_names.txt"), 'w') as f:
        for name in feature_names:
            f.write(f"{name}\n")
    
    print(f"Data saved to {output_dir}/")


def main():
    """メイン処理"""
    # MT5初期化
    if not init_mt5():
        return
    
    try:
        # データ収集期間（過去2年分）
        end_date = datetime.now()
        start_date = end_date - timedelta(days=730)
        
        print(f"Collecting data from {start_date} to {end_date}")
        print(f"Symbols: {len(SYMBOLS)}")
        print("=" * 50)
        
        # データ収集・処理
        X, y, feature_names = collect_and_process_data(
            SYMBOLS, 
            start_date, 
            end_date,
            sequence_length=12
        )
        
        if len(X) > 0:
            # データ保存
            save_data(X, y, feature_names, "data")
            print("\nData collection completed!")
        else:
            print("\nNo data collected!")
            
    finally:
        shutdown_mt5()


if __name__ == "__main__":
    main()

