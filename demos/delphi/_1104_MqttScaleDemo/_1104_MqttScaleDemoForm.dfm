object FormScale: TFormScale
  Left = 0
  Top = 0
  Caption = 'MQTT 1104 - '#36830#25509#35268#27169#21387#27979#21488
  ClientHeight = 800
  ClientWidth = 1280
  Color = 16119544
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  Position = poScreenCenter
  Scaled = True
  OnClose = FormClose
  PixelsPerInch = 96
  TextHeight = 12
  Constraints.MinHeight = 680
  Constraints.MinWidth = 1024
  object FHead: TPanel
    Left = 0
    Top = 0
    Width = 1280
    Height = 66
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    object FTitle: TLabel
      Left = 20
      Top = 10
      Caption = 'Z.MQTT '#36830#25509#35268#27169#21387#27979#21488
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 2105376
      Font.Height = -21
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object FSubtitle: TLabel
      Left = 20
      Top = 38
      Caption = #26412#31383#21475#21019#24314#26381#21153#22120' + '#19968#20010' Reactor '#39537#21160' N '#26465#36830#25509#12290#25353'"'#21551#21160'"'#30475#26354#32447#29228#21319#65292#25353'"'#24191#25773#19968#26465'"'#30475#19968#26465#28040#24687#25159#20986#21040#25152#26377#35746#38405#32773#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object FVersionCap: TLabel
      Left = 1066
      Top = 26
      Caption = #21327#35758#29256#26412
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      Anchors = [akTop, akRight]
    end
    object FCbVersion: TComboBox
      Left = 1130
      Top = 22
      Width = 130
      Height = 24
      Hint = 'MQIsdp/3 '#183' MQTT/4 '#183' MQTT/5'#65288#24102#23646#24615#65289
      ParentShowHint = False
      ShowHint = True
      Style = csDropDownList
      ItemIndex = 1
      Items.Strings = (
        'MQTT 3.1'
        'MQTT 3.1.1'
        'MQTT 5.0')
      Anchors = [akTop, akRight]
    end
  end
  object FParams: TPanel
    Left = 0
    Top = 66
    Width = 1280
    Height = 50
    Align = alTop
    BevelOuter = bvNone
    Color = 15593458
    ParentBackground = False
    object FCapTarget: TLabel
      Left = 20
      Top = 16
      Caption = #30446#26631#36830#25509#25968
    end
    object FCapWorkers: TLabel
      Left = 184
      Top = 16
      Caption = 'worker'
    end
    object FCapPort: TLabel
      Left = 292
      Top = 16
      Caption = #31471#21475
    end
    object FEdTarget: TEdit
      Left = 92
      Top = 12
      Width = 80
      Height = 23
      Text = '2000'
    end
    object FEdWorkers: TEdit
      Left = 236
      Top = 12
      Width = 44
      Height = 23
      Text = '8'
    end
    object FEdPort: TEdit
      Left = 324
      Top = 12
      Width = 64
      Height = 23
      Enabled = False
    end
    object FBtnStart: TButton
      Left = 400
      Top = 11
      Width = 100
      Height = 28
      Caption = #21551#21160
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      OnClick = BtnStartClick
    end
    object FBtnStop: TButton
      Left = 508
      Top = 11
      Width = 100
      Height = 28
      Caption = #20572#27490#24182#26029#24320
      Enabled = False
      OnClick = BtnStopClick
    end
    object FBtnBroadcast: TButton
      Left = 616
      Top = 11
      Width = 120
      Height = 28
      Caption = #24191#25773#19968#26465
      Enabled = False
      OnClick = BtnBroadcastClick
    end
    object FLight: TShape
      Left = 752
      Top = 19
      Width = 12
      Height = 12
      Brush.Color = 12434877
      Pen.Color = 9474192
      Shape = stCircle
    end
    object FState: TLabel
      Left = 770
      Top = 17
      Caption = #31354#38386
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
  end
  object FStats: TGridPanel
    Left = 0
    Top = 116
    Width = 1280
    Height = 84
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ColumnCollection = <
      item
        Value = 16.666666666666670000
      end
      item
        Value = 16.666666666666670000
      end
      item
        Value = 16.666666666666670000
      end
      item
        Value = 16.666666666666670000
      end
      item
        Value = 16.666666666666670000
      end
      item
        Value = 16.666666666666660000
      end>
    ControlCollection = <
      item
        Column = 0
        Control = FStatCell0
        Row = 0
      end
      item
        Column = 1
        Control = FStatCell1
        Row = 0
      end
      item
        Column = 2
        Control = FStatCell2
        Row = 0
      end
      item
        Column = 3
        Control = FStatCell3
        Row = 0
      end
      item
        Column = 4
        Control = FStatCell4
        Row = 0
      end
      item
        Column = 5
        Control = FStatCell5
        Row = 0
      end>
    ParentBackground = False
    RowCollection = <
      item
        Value = 100.000000000000000000
      end>
    object FStatCell0: TPanel
      Left = 1
      Top = 1
      Width = 212
      Height = 82
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap0: TLabel
        Left = 16
        Top = 12
        Caption = 'TCP '#24050#36830
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal0: TLabel
        Left = 16
        Top = 30
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -20
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell1: TPanel
      Left = 214
      Top = 1
      Width = 212
      Height = 82
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap1: TLabel
        Left = 16
        Top = 12
        Caption = #24050#35746#38405
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal1: TLabel
        Left = 16
        Top = 30
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -20
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell2: TPanel
      Left = 427
      Top = 1
      Width = 212
      Height = 82
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap2: TLabel
        Left = 16
        Top = 12
        Caption = #25910#21040#21103#26412
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal2: TLabel
        Left = 16
        Top = 30
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -20
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell3: TPanel
      Left = 640
      Top = 1
      Width = 212
      Height = 82
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap3: TLabel
        Left = 16
        Top = 12
        Caption = #35299#26512#38169#35823
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal3: TLabel
        Left = 16
        Top = 30
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -20
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell4: TPanel
      Left = 853
      Top = 1
      Width = 212
      Height = 82
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap4: TLabel
        Left = 16
        Top = 12
        Caption = #26381#21153#22120#23458#25143#31471
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal4: TLabel
        Left = 16
        Top = 30
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -20
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell5: TPanel
      Left = 1066
      Top = 1
      Width = 213
      Height = 82
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap5: TLabel
        Left = 16
        Top = 12
        Caption = #32791#26102
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal5: TLabel
        Left = 16
        Top = 30
        Caption = '0.0 s'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -20
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
  end
  object FLogPanel: TPanel
    Left = 0
    Top = 630
    Width = 1280
    Height = 170
    Align = alBottom
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    object FLogCaption: TLabel
      Left = 0
      Top = 0
      Width = 1280
      Height = 22
      Align = alTop
      Caption = '  '#21387#27979#26085#24535
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object FLog: TMemo
      Left = 0
      Top = 22
      Width = 1280
      Height = 148
      Align = alClient
      BorderStyle = bsNone
      Color = 16579836
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Consolas'
      Font.Style = []
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      WordWrap = False
    end
  end
  object FChartPanel: TPanel
    Left = 0
    Top = 200
    Width = 1280
    Height = 430
    Align = alClient
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    object FChartCap: TLabel
      Left = 12
      Top = 6
      Caption = #24050#35746#38405#36830#25509#25968#38543#26102#38388#21464#21270#65288#27599' 250 ms '#37319#26679#65289
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 2631728
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object FChart: TPaintBox
      Left = 12
      Top = 26
      Width = 1256
      Height = 396
      Anchors = [akLeft, akTop, akRight, akBottom]
      OnPaint = ChartPaint
    end
  end
  object FTimer: TTimer
    Interval = 250
    OnTimer = TimerTick
    Left = 32
    Top = 24
  end
end
