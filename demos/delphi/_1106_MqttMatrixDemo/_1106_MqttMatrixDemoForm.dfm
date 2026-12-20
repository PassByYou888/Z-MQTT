object FormMatrix: TFormMatrix
  Left = 0
  Top = 0
  Caption = 'MQTT 1106 - '#21327#35758#20114#36890#30697#38453#21488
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
      Caption = 'Z.MQTT '#21327#35758#20114#36890#30697#38453#21488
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
      Caption = #21516#19968' Broker '#19978#65292'3.1 / 3.1.1 / 5.0 '#20004#20004#20114#21457#65306#27599#26684#26159#19968#36718#30495#36830#25509' + '#35746#38405' + '#21457#24067' + '#25910#21253#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object FProtoCap: TLabel
      Left = 980
      Top = 34
      Width = 78
      Height = 21
      Anchors = [akTop, akRight]
      Caption = #40664#35748#21327#35758
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object FCbProto: TComboBox
      Left = 1068
      Top = 28
      Width = 196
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
      OnChange = ProtoChanged
      Items.Strings = (
        'MQTT 3.1 (MQIsdp/3)'
        'MQTT 3.1.1 (MQTT/4)'
        'MQTT 5.0 (MQTT/5)')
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
        Caption = #36890#36807#26684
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
        Caption = '0'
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
        Caption = #22833#36133#26684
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
        Caption = #26368#24930#19968#26684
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
        Caption = '0 ms'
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
        Caption = #26381#21153#31471#36830#25509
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
    object FBtnRun: TButton
      Left = 18
      Top = 14
      Width = 130
      Height = 36
      Caption = #20840#37096#36305#19968#36941
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 0
      OnClick = BtnRunClick
    end
    object FBtnClear: TButton
      Left = 156
      Top = 14
      Width = 110
      Height = 36
      Caption = #28165#31354#30697#38453
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = BtnClearClick
    end
    object FBtnStart: TButton
      Left = 272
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
      Left = 400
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
      Left = 510
      Top = 26
      Width = 12
      Height = 12
      Brush.Color = 12434877
      Pen.Color = 9474192
      Shape = stCircle
    end
    object FStateText: TLabel
      Left = 530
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
    object FCardShot: TPanel
      Left = 12
      Top = 8
      Width = 322
      Height = 554
      Align = alLeft
      AlignWithMargins = True
      Margins.Left = 12
      Margins.Top = 8
      Margins.Right = 0
      Margins.Bottom = 8
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FShotCap: TLabel
        Left = 14
        Top = 10
        Caption = #21333#26465#35797#21457
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
      object FCapPub: TLabel
        Left = 14
        Top = 40
        Width = 84
        Height = 21
        Anchors = [akTop, akRight]
        Caption = #21457#24067#26041#29256#26412
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6316128
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object FCapSub: TLabel
        Left = 14
        Top = 92
        Width = 84
        Height = 21
        Anchors = [akTop, akRight]
        Caption = #35746#38405#26041#29256#26412
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6316128
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object FCapTopic: TLabel
        Left = 14
        Top = 144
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
      object FCapPayload: TLabel
        Left = 14
        Top = 196
        Width = 32
        Height = 21
        Anchors = [akTop, akRight]
        Caption = #20869#23481
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6316128
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object FCapQoS: TLabel
        Left = 14
        Top = 248
        Width = 32
        Height = 21
        Anchors = [akTop, akRight]
        Caption = 'QoS'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6316128
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object FShotHint: TLabel
        Left = 14
        Top = 304
        Width = 294
        Height = 36
        Anchors = [akTop, akRight]
        Caption = #36825#19968#26465#20250#26032#36215#20004#20010#23458#25143#31471#65292#21457#23436#23601#26029#65292#32467#26524#20889#36827#21491#36793#26085#24535#12290
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6316128
        Font.Height = -15
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        WordWrap = True
      end
      object FAboutCaption: TLabel
        Left = 14
        Top = 344
        Caption = #19977#20010#29256#26412#24046#22312#21738
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
      object FCbPubVer: TComboBox
        Left = 14
        Top = 62
        Width = 294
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
          'MQTT 3.1'
          'MQTT 3.1.1'
          'MQTT 5.0')
      end
      object FCbSubVer: TComboBox
        Left = 14
        Top = 114
        Width = 294
        Height = 29
        Anchors = [akTop, akRight]
        Style = csDropDownList
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 1
        Items.Strings = (
          'MQTT 3.1'
          'MQTT 3.1.1'
          'MQTT 5.0')
      end
      object FEdTopic: TEdit
        Left = 14
        Top = 166
        Width = 294
        Height = 29
        Anchors = [akTop, akRight]
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 2
        Text = 'matrix/demo'
      end
      object FEdPayload: TEdit
        Left = 14
        Top = 218
        Width = 294
        Height = 29
        Anchors = [akTop, akRight]
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 3
        Text = 'payload from 1106'
      end
      object FCbQoS: TComboBox
        Left = 14
        Top = 270
        Width = 110
        Height = 29
        Anchors = [akTop]
        Style = csDropDownList
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 4
        Items.Strings = (
          'QoS 0'
          'QoS 1'
          'QoS 2')
      end
      object FBtnShot: TButton
        Left = 140
        Top = 268
        Width = 168
        Height = 32
        Anchors = [akTop, akRight]
        Caption = #35797#21457#19968#26465
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 5
        OnClick = BtnShotClick
      end
      object FAbout: TMemo
        Left = 8
        Top = 374
        Width = 306
        Height = 172
        Anchors = [akLeft, akTop, akRight, akBottom]
        BorderStyle = bsNone
        Color = 16579836
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 4210752
        Font.Height = -15
        Font.Name = 'Segoe UI'
        Font.Style = []
        Lines.Strings = (
          '3.1  : '#21327#35758#21517' MQIsdp'#65292#32423#21035' 3'#65292#27809#26377#23646#24615#22359#12290
          '3.1.1: '#21327#35758#21517' MQTT'#65292#32423#21035' 4'#65292#21516#26679#27809#26377#23646#24615#22359#12290
          '5.0  : '#21327#35758#21517' MQTT'#65292#32423#21035' 5'#65292#21508#25253#25991#22810#19968#27573#23646#24615#38271#24230#23383#27573#65292#31354#23646#24615#26102#27604' 3.1.1 '#38271' 1 '#23383#33410#12290
          )
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssVertical
        TabOrder = 6
      end
    end
    object FCardLog: TPanel
      Left = 924
      Top = 8
      Width = 344
      Height = 554
      Align = alRight
      AlignWithMargins = True
      Margins.Left = 0
      Margins.Top = 8
      Margins.Right = 12
      Margins.Bottom = 8
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FLogCap: TLabel
        Left = 14
        Top = 10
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
        Top = 38
        Width = 316
        Height = 504
        Anchors = [akLeft, akTop, akRight, akBottom]
        BorderStyle = bsNone
        Color = 16579836
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -13
        Font.Name = 'Consolas'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 0
        WordWrap = False
      end
    end
    object FCardGrid: TPanel
      Left = 334
      Top = 8
      Width = 590
      Height = 554
      Align = alClient
      AlignWithMargins = True
      Margins.Left = 0
      Margins.Top = 8
      Margins.Right = 0
      Margins.Bottom = 8
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FGridCap: TLabel
        Left = 16
        Top = 10
        Width = 558
        Height = 21
        Anchors = [akLeft, akTop, akRight]
        AutoSize = False
        Caption = #20114#36890#30697#38453#65306#34892' = '#21457#24067#26041#29256#26412#65292#21015' = '#35746#38405#26041#29256#26412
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
        Width = 562
        Height = 504
        Anchors = [akLeft, akTop, akRight, akBottom]
        ColCount = 4
        DefaultColWidth = 146
        DefaultRowHeight = 46
        FixedCols = 1
        RowCount = 4
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRowSelect]
        TabOrder = 0
        OnDrawCell = GridDrawCell
        ColWidths = (
          120
          146
          146
          146)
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
