object FormSession: TFormSession
  Left = 0
  Top = 0
  Caption = 'MQTT 1107 - '#20250#35805#19982#31163#32447#38431#21015#21488
  ClientHeight = 800
  ClientWidth = 1280
  Color = 16053492
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  Scaled = True
  OnClose = FormClose
  OnResize = FormResize
  OnShow = FormShow
  PixelsPerInch = 96
  TextHeight = 21
  Constraints.MinHeight = 720
  Constraints.MinWidth = 1024
  object FHead: TPanel
    Left = 0
    Top = 0
    Width = 1280
    Height = 86
    Align = alTop
    BevelOuter = bvNone
    Color = 16579836
    ParentBackground = False
    object FTitle: TLabel
      Left = 20
      Top = 10
      Caption = 'Z.MQTT '#20250#35805#19982#31163#32447#38431#21015#21488
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 2105376
      Font.Height = -27
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object FSubtitle: TLabel
      Left = 20
      Top = 50
      Caption = #21516#19968#20010' ClientID '#36208#22235#27493#65306#24314#20250#35805' '#8594' '#31163#32447#22534#31215' '#8594' '#26029#32447#37325#36830#34917#21457' '#8594' CleanStart '#28165#31354#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object FProtoCap: TLabel
      Left = 1000
      Top = 34
      Width = 76
      Height = 21
      Anchors = [akTop, akRight]
      Caption = #21327#35758#29256#26412
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object FCbProto: TComboBox
      Left = 1084
      Top = 28
      Width = 176
      Height = 29
      Anchors = [akTop, akRight]
      Style = csDropDownList
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 0
      Items.Strings = (
        'MQTT 3.1.1'
        'MQTT 5.0')
    end
  end
  object FStats: TGridPanel
    Left = 0
    Top = 86
    Width = 1280
    Height = 80
    Align = alTop
    BevelOuter = bvNone
    Color = 16053492
    ColumnCollection = <
      item
        Value = 20.000000000000000000
      end
      item
        Value = 20.000000000000000000
      end
      item
        Value = 20.000000000000000000
      end
      item
        Value = 20.000000000000000000
      end
      item
        Value = 20.000000000000000000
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
      end>
    ParentBackground = False
    RowCollection = <
      item
        Value = 100.000000000000000000
      end>
    object FStatCell0: TPanel
      Left = 1
      Top = 1
      Width = 254
      Height = 78
      BevelOuter = bvNone
      Color = 16053492
      ParentBackground = False
      object FStatCap0: TLabel
        Left = 18
        Top = 8
        Caption = #20250#35805#20445#30041
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6316128
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal0: TLabel
        Left = 18
        Top = 32
        Caption = '-'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -24
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell1: TPanel
      Left = 256
      Top = 1
      Width = 254
      Height = 78
      BevelOuter = bvNone
      Color = 16053492
      ParentBackground = False
      object FStatCap1: TLabel
        Left = 18
        Top = 8
        Caption = #31163#32447#22534#31215
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6316128
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal1: TLabel
        Left = 18
        Top = 32
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -24
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell2: TPanel
      Left = 511
      Top = 1
      Width = 254
      Height = 78
      BevelOuter = bvNone
      Color = 16053492
      ParentBackground = False
      object FStatCap2: TLabel
        Left = 18
        Top = 8
        Caption = #37325#36830#25910#21040
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6316128
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal2: TLabel
        Left = 18
        Top = 32
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -24
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell3: TPanel
      Left = 766
      Top = 1
      Width = 254
      Height = 78
      BevelOuter = bvNone
      Color = 16053492
      ParentBackground = False
      object FStatCap3: TLabel
        Left = 18
        Top = 8
        Caption = #26399#26395#26465#25968
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6316128
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal3: TLabel
        Left = 18
        Top = 32
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -24
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell4: TPanel
      Left = 1021
      Top = 1
      Width = 258
      Height = 78
      BevelOuter = bvNone
      Color = 16053492
      ParentBackground = False
      object FStatCap4: TLabel
        Left = 18
        Top = 8
        Caption = #25253#25991' '#20837' / '#20986
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6316128
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal4: TLabel
        Left = 18
        Top = 32
        Caption = '0 / 0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -24
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
  end
  object FBottom: TPanel
    Left = 0
    Top = 736
    Width = 1280
    Height = 64
    Align = alBottom
    BevelOuter = bvNone
    Color = 16579836
    ParentBackground = False
    object FBtnAll: TButton
      Left = 18
      Top = 14
      Width = 150
      Height = 36
      Caption = #19968#38190#36305#23436#22235#27493
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 0
      OnClick = BtnAllClick
    end
    object FBtnReset: TButton
      Left = 178
      Top = 14
      Width = 110
      Height = 36
      Caption = #37325#32622#20250#35805
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = BtnResetClick
    end
    object FBtnStart: TButton
      Left = 300
      Top = 14
      Width = 120
      Height = 36
      Caption = #21551#21160#26381#21153#22120
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 2
      OnClick = BtnStartClick
    end
    object FBtnStop: TButton
      Left = 428
      Top = 14
      Width = 90
      Height = 36
      Caption = #20572#27490
      Enabled = False
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 3
      OnClick = BtnStopClick
    end
    object FLight: TShape
      Left = 536
      Top = 26
      Width = 12
      Height = 12
      Brush.Color = 12434877
      Pen.Color = 9474192
      Shape = stCircle
    end
    object FStateText: TLabel
      Left = 556
      Top = 20
      Caption = #26410#21551#21160
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object FBody: TPanel
    Left = 0
    Top = 166
    Width = 1280
    Height = 570
    Align = alClient
    BevelOuter = bvNone
    Color = 16053492
    ParentBackground = False
    object FLeftCol: TPanel
      Left = 12
      Top = 8
      Width = 384
      Height = 554
      Align = alLeft
      AlignWithMargins = True
      Margins.Left = 12
      Margins.Top = 8
      Margins.Right = 0
      Margins.Bottom = 8
      BevelOuter = bvNone
      Color = 16053492
      ParentBackground = False
      object FCardCtl: TPanel
        Left = 0
        Top = 0
        Width = 384
        Height = 344
        Align = alTop
        AlignWithMargins = True
        Margins.Left = 0
        Margins.Top = 0
        Margins.Right = 0
        Margins.Bottom = 8
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        object FCardCap: TLabel
          Left = 14
          Top = 10
          Caption = #20250#35805#21442#25968
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object FCapClientID: TLabel
          Left = 14
          Top = 40
          Width = 58
          Height = 21
          Anchors = [akTop, akRight]
          Caption = 'ClientID'
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 6316128
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
        end
        object FCapTopic: TLabel
          Left = 14
          Top = 100
          Width = 32
          Height = 21
          Anchors = [akTop, akRight]
          Caption = #20027#39064
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 6316128
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
        end
        object FCapCount: TLabel
          Left = 14
          Top = 160
          Width = 126
          Height = 21
          Anchors = [akTop, akRight]
          Caption = #31163#32447#26399#38388#25237#20960#26465
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 6316128
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
        end
        object FEdClientID: TEdit
          Left = 14
          Top = 62
          Width = 356
          Height = 29
          Anchors = [akTop, akRight]
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          TabOrder = 0
          Text = 'demo-1107-sub'
        end
        object FEdTopic: TEdit
          Left = 14
          Top = 122
          Width = 356
          Height = 29
          Anchors = [akTop, akRight]
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          TabOrder = 1
          Text = 'demo/1107/queue'
        end
        object FEdCount: TEdit
          Left = 14
          Top = 182
          Width = 356
          Height = 29
          Anchors = [akTop, akRight]
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          TabOrder = 2
          Text = '5'
        end
        object FChkClean: TCheckBox
          Left = 14
          Top = 222
          Width = 356
          Height = 24
          Anchors = [akTop, akRight]
          Caption = #37325#36830#26102' CleanStart'#65288#28165#31354#20250#35805#65289
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          TabOrder = 3
        end
        object FHint: TLabel
          Left = 12
          Top = 252
          Width = 360
          Height = 80
          Anchors = [akLeft, akTop, akRight, akBottom]
          AutoSize = False
          Caption = #22235#27493#29992#21516#19968#20010' ClientID'#65292#39564#35777#20250#35805#20445#30041#19982#31163#32447#34917#21457#12290'5.0 '#38656' Session Expiry > 0'#65288#26412#28436#31034' 3600 '#31186#65289#65307'3.1.1 '#26080#27492#23646#24615#65292'CleanSession=0 '#21363#38271#26399#20445#30041#12290
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 4210752
          Font.Height = -15
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
      end
      object FCardLog: TPanel
        Left = 0
        Top = 352
        Width = 384
        Height = 202
        Align = alClient
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        object FLogCap: TLabel
          Left = 14
          Top = 8
          Caption = #26085#24535
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object FLog: TMemo
          Left = 14
          Top = 34
          Width = 356
          Height = 156
          Anchors = [akLeft, akTop, akRight, akBottom]
          BorderStyle = bsNone
          Color = 16579836
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -12
          Font.Name = 'Consolas'
          Font.Style = []
          ParentFont = False
          ReadOnly = True
          ScrollBars = ssBoth
          TabOrder = 0
          WordWrap = False
        end
      end
    end
    object FCardGrid: TPanel
      Left = 396
      Top = 8
      Width = 872
      Height = 554
      Align = alClient
      AlignWithMargins = True
      Margins.Left = 0
      Margins.Top = 8
      Margins.Right = 12
      Margins.Bottom = 8
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FGridCap: TLabel
        Left = 16
        Top = 10
        Width = 840
        Height = 21
        Anchors = [akLeft, akTop, akRight]
        AutoSize = False
        Caption = #22235#27493#32467#26524#65288#21516#19968#20010' ClientID '#36830#32493#36208#22235#27493#65292#31532' 4 '#27493#26159#21453#20363#23545#29031#65289
        EllipsisPosition = epEndEllipsis
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
      object FGrid: TStringGrid
        Left = 14
        Top = 38
        Width = 848
        Height = 504
        Anchors = [akLeft, akTop, akRight, akBottom]
        ColCount = 3
        DefaultColWidth = 280
        DefaultRowHeight = 58
        FixedCols = 0
        RowCount = 5
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRowSelect]
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -15
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 0
        OnDrawCell = GridDrawCell
        ColWidths = (
          356
          170
          322)
      end
    end
  end
  object FTimer: TTimer
    Interval = 250
    OnTimer = TimerTick
    Left = 32
    Top = 32
  end
end
