object FormSuite: TFormSuite
  Left = 0
  Top = 0
  Caption = 'MQTT 1105 - '#20840#29305#24615#26657#39564#21488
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
  OnShow = FormShow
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
      Caption = 'Z.MQTT '#20840#29305#24615#26657#39564#21488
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
      Caption = #31383#21475#20869#36215#30495#23454' broker'#65292#24037#20316#32447#31243#29992#30495' TCP '#23458#25143#31471#36305#23436#21327#35758#20840#29305#24615#65306#20004#20010#29256#26412#12289'QoS 0/1/2'#12289#36890#37197#36335#30001#12289#20445#30041#28040#24687#12289#36951#22065#12289#25345#20037#20250#35805#31163#32447#38431#21015#12289#20849#20139#35746#38405#12289#36864#35746#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object FBanner: TLabel
      Left = 1010
      Top = 24
      Width = 250
      Height = 26
      Alignment = taRightJustify
      Anchors = [akTop, akRight]
      Caption = #65288#26410#36816#34892#65289
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -19
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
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
    object FBtnRun: TButton
      Left = 20
      Top = 11
      Width = 150
      Height = 28
      Caption = #36816#34892#20840#37096#29305#24615#26657#39564
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      OnClick = BtnRunClick
    end
    object FBtnStop: TButton
      Left = 178
      Top = 11
      Width = 100
      Height = 28
      Caption = #20013#27490
      Enabled = False
      OnClick = BtnStopClick
    end
    object FBtnClear: TButton
      Left = 286
      Top = 11
      Width = 100
      Height = 28
      Caption = #28165#31354#26085#24535
      OnClick = BtnClearClick
    end
    object FLight: TShape
      Left = 404
      Top = 19
      Width = 12
      Height = 12
      Brush.Color = 12434877
      Pen.Color = 9474192
      Shape = stCircle
    end
    object FState: TLabel
      Left = 422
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
        Value = 33.333333333333330000
      end
      item
        Value = 33.333333333333330000
      end
      item
        Value = 33.333333333333340000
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
      end>
    ParentBackground = False
    RowCollection = <
      item
        Value = 100.000000000000000000
      end>
    object FStatCell0: TPanel
      Left = 1
      Top = 1
      Width = 425
      Height = 82
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap0: TLabel
        Left = 16
        Top = 12
        Caption = #36890#36807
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
      Left = 427
      Top = 1
      Width = 425
      Height = 82
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap1: TLabel
        Left = 16
        Top = 12
        Caption = #22833#36133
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
      Left = 853
      Top = 1
      Width = 426
      Height = 82
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap2: TLabel
        Left = 16
        Top = 12
        Caption = #29992#26102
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
    Top = 200
    Width = 1280
    Height = 600
    Align = alClient
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    object FLogCaption: TLabel
      Left = 0
      Top = 0
      Width = 1280
      Height = 22
      Align = alTop
      Caption = '  '#26657#39564#36755#20986#65288#24038#20391' PASS/FAIL '#36880#26465#21015#20986#65289
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object FMemo: TMemo
      Left = 0
      Top = 22
      Width = 1280
      Height = 578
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
  object FTimer: TTimer
    Interval = 250
    OnTimer = TimerTick
    Left = 32
    Top = 24
  end
end
