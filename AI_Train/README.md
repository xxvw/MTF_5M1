# ONNX Price Prediction Model

30分先の価格方向を予測するLSTMモデル（MT5 EA統合用）

## 概要

このモジュールは、5分足データから30分後（6本先）の価格方向（上昇/下降）を予測する
LSTMモデルを訓練し、ONNXフォーマットでエクスポートします。

## 特徴量

プライスアクションベースの特徴量（インジケーター不使用）：

1. **リターン特徴量**: 1/3/6/12本前からの変化率
2. **ボラティリティ**: 6/12/24本のローリング標準偏差
3. **ローソク足パターン**: ボディサイズ、方向、上下ヒゲ
4. **価格構造**: 高値/安値からの距離、レンジ位置
5. **モメンタム**: 価格の変化速度と加速度
6. **ボリューム**: 平均との比率、トレンド
7. **時間特徴量**: ロンドン/NY/オーバーラップセッション

## セットアップ

### 1. Python環境の準備

```bash
cd Python
pip install -r requirements.txt
```

### 2. MT5との接続確認

MT5が起動していることを確認してください。
Python APIはMT5経由でデータを取得します。

## 使用方法

### Step 1: データ収集

```bash
python data_collector.py
```

- 過去2年分の5分足データを15通貨ペアから収集
- 特徴量を計算して `data/` フォルダに保存

### Step 2: モデル訓練

```bash
python model_trainer.py
```

- LSTMモデルを訓練
- Early Stopping、Learning Rate Reduction適用
- `models/` フォルダにベストモデルを保存

### Step 3: ONNXエクスポート

```bash
python export_onnx.py
```

- KerasモデルをONNXに変換
- 検証テストを実行
- MT5用のスケーラーパラメータを出力
- ONNXファイルを `../Files/models/` にコピー

## MT5での使用

### 設定

1. ONNXモデルファイルを `MQL5/Files/models/price_predictor.onnx` に配置

2. EAの設定で以下を有効化：
   - `ONNX予測を使用` = true
   - `ONNXモデルパス` = "models\\price_predictor.onnx"
   - `予測閾値` = 0.15（デフォルト）
   - `ONNXは確認のみ` = true（推奨）

### 動作モード

#### 確認モード（推奨）
- 既存のプライスアクションシグナルをONNXで確認
- ONNXが反対方向を予測した場合、エントリーをキャンセル
- より保守的なトレード

#### 単独モード
- ONNXシグナルを直接使用
- プライスアクションシグナルを上書き
- より積極的なトレード（要検証）

## ファイル構成

```
Python/
├── requirements.txt      # 依存パッケージ
├── data_collector.py     # MT5データ収集・前処理
├── model_trainer.py      # LSTMモデル訓練
├── export_onnx.py        # ONNXエクスポート
├── data/                 # 訓練データ（自動生成）
│   ├── X_train.npy
│   ├── y_train.npy
│   └── feature_names.txt
└── models/               # モデル・設定（自動生成）
    ├── best_model.keras
    ├── final_model.keras
    ├── price_predictor.onnx
    ├── scaler.pkl
    ├── scaler_mean.npy
    ├── scaler_scale.npy
    └── model_config.pkl
```

## 注意事項

1. **モデルの再訓練**: 市場環境の変化に応じて定期的な再訓練を推奨
2. **バックテスト**: ONNXモデル使用前に十分なバックテストを実施
3. **GPU**: 訓練にはGPUの使用を推奨（オプション）
4. **メモリ**: 大量のデータを扱うため、8GB以上のRAMを推奨

## トラブルシューティング

### MT5接続エラー
- MT5が起動していることを確認
- ターミナルのAlgoTradingが有効になっているか確認

### ONNX変換エラー
- tf2onnxのバージョンを確認
- opset versionを調整（現在: 13）

### MT5でモデルが読み込めない
- ファイルパスを確認（`Files/models/`内に配置）
- ONNXファイルの整合性を確認

