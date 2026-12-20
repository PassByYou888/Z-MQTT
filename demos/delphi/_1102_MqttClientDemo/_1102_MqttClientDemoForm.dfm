object FormClient: TFormClient
  Left = 0
  Top = 0
  Caption = 'MQTT 1102 - '#23458#25143#31471#29305#24615#21488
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
  OnResize = FormResize
  OnShow = FormShow
  PixelsPerInch = 96
  TextHeight = 12
  Constraints.MinHeight = 720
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
      Caption = 'Z.MQTT '#23458#25143#31471#29305#24615#21488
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
      Caption = #26412#31383#21475#20869#32622#26381#21153#22120#65288#31471#21475#33258#21160#20998#37197#65289#12290#21487#35746#38405'/'#36864#35746#12289#21457#24067' QoS 0/1/2'#65292#21491#20391#23454#26102#26174#31034#25910#21040#30340#28040#24687#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object FProtoCap: TLabel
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
    object FCbProto: TComboBox
      Left = 1130
      Top = 22
      Width = 130
      Height = 24
      Hint = 'MQIsdp/3 '#183' MQTT/4 '#183' MQTT/5'#65288#24102#23646#24615#65289
      ParentShowHint = False
      ShowHint = True
      Style = csDropDownList
      ItemIndex = 2
      Items.Strings = (
        'MQTT 3.1'
        'MQTT 3.1.1'
        'MQTT 5.0')
      Anchors = [akTop, akRight]
    end
  end
  object FStats: TGridPanel
    Left = 0
    Top = 66
    Width = 1280
    Height = 72
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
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
      Height = 70
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap0: TLabel
        Left = 16
        Top = 10
        Caption = #36830#25509#29366#24577
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal0: TLabel
        Left = 16
        Top = 28
        Caption = #26410#36830#25509
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -20
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell1: TPanel
      Left = 256
      Top = 1
      Width = 254
      Height = 70
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap1: TLabel
        Left = 16
        Top = 10
        Caption = #25910#21253
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal1: TLabel
        Left = 16
        Top = 28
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
      Left = 511
      Top = 1
      Width = 254
      Height = 70
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap2: TLabel
        Left = 16
        Top = 10
        Caption = #21457#21253
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal2: TLabel
        Left = 16
        Top = 28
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
      Left = 766
      Top = 1
      Width = 254
      Height = 70
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap3: TLabel
        Left = 16
        Top = 10
        Caption = #25910#21040#28040#24687
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal3: TLabel
        Left = 16
        Top = 28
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
      Left = 1021
      Top = 1
      Width = 254
      Height = 70
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCap4: TLabel
        Left = 16
        Top = 10
        Caption = #35746#38405#25968
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatVal4: TLabel
        Left = 16
        Top = 28
        Caption = '0'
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
    Top = 640
    Width = 1280
    Height = 160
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
      Caption = '  '#21327#35758#26085#24535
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
      Height = 138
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
  object FBody: TPanel
    Left = 0
    Top = 138
    Width = 1280
    Height = 502
    Align = alClient
    BevelOuter = bvNone
    ParentBackground = False
    object FC1: TPanel
      Left = 0
      Top = 0
      Width = 340
      Height = 502
      Align = alLeft
      BevelOuter = bvNone
      Color = 16119544
      ParentBackground = False
      object FCardConn: TPanel
        Left = 8
        Top = 8
        Width = 324
        Height = 258
        Align = alTop
        AlignWithMargins = True
        BevelOuter = bvNone
        Color = clWhite
        Margins.Left = 8
        Margins.Top = 8
        Margins.Right = 8
        Margins.Bottom = 0
        ParentBackground = False
        object FConnTitle: TLabel
          Left = 12
          Top = 8
          Caption = #36830#25509#21442#25968
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 2631728
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object FLabelHost2: TLabel
          Left = 12
          Top = 40
          Caption = #26381#21153#22120
        end
        object FLabelPort2: TLabel
          Left = 12
          Top = 72
          Caption = #31471#21475
        end
        object FLabelClientID: TLabel
          Left = 12
          Top = 104
          Caption = #23458#25143#31471' ID'
        end
        object FLabelKeepAlive: TLabel
          Left = 12
          Top = 136
          Caption = 'KeepAlive'
        end
        object FEdHost: TEdit
          Left = 96
          Top = 36
          Width = 120
          Height = 23
          Enabled = False
          Text = '127.0.0.1'
        end
        object FChkExternal: TCheckBox
          Left = 222
          Top = 38
          Width = 96
          Height = 20
          Hint = #21246#36873#21518#19981#20877#21551#21160#20869#32622#26381#21153#22120#65292#30452#25509#36830#19979#38754#30340#22320#22336#21644#31471#21475
          Caption = #22806#37096' Broker'
          ParentShowHint = False
          ShowHint = True
          OnClick = ExternalChanged
        end
        object FEdPort: TEdit
          Left = 96
          Top = 68
          Width = 80
          Height = 23
          Enabled = False
        end
        object FEdClientID: TEdit
          Left = 96
          Top = 100
          Width = 180
          Height = 23
          Anchors = [akLeft, akTop, akRight]
          Text = 'demo-1102-client'
        end
        object FEdKeepAlive: TEdit
          Left = 96
          Top = 132
          Width = 60
          Height = 23
          Text = '60'
        end
        object FCbClean: TCheckBox
          Left = 12
          Top = 164
          Width = 200
          Height = 20
          Caption = 'CleanStart'#65288#28165#31354#20250#35805#65289
          Checked = True
          State = cbChecked
        end
        object FCbAutoReconnect: TCheckBox
          Left = 12
          Top = 188
          Width = 200
          Height = 20
          Caption = #26029#32447#33258#21160#37325#36830#65288'2 '#31186#65289
        end
        object FBtnConnect: TButton
          Left = 12
          Top = 218
          Width = 100
          Height = 28
          Caption = #36830#25509
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
          OnClick = BtnConnectClick
        end
        object FBtnDisconnect: TButton
          Left = 120
          Top = 218
          Width = 100
          Height = 28
          Caption = #26029#24320
          OnClick = BtnDisconnectClick
        end
        object FLight: TShape
          Left = 238
          Top = 224
          Width = 12
          Height = 12
          Brush.Color = 12434877
          Pen.Color = 9474192
          Shape = stCircle
        end
        object FStateText: TLabel
          Left = 256
          Top = 222
          Caption = #26410#36830#25509
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 6316128
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
      end
      object FCardNote: TPanel
        Left = 8
        Top = 274
        Width = 324
        Height = 220
        Align = alClient
        AlignWithMargins = True
        BevelOuter = bvNone
        Color = clWhite
        Margins.Left = 8
        Margins.Top = 8
        Margins.Right = 8
        Margins.Bottom = 8
        ParentBackground = False
        object FNoteTitle: TLabel
          Left = 12
          Top = 8
          Caption = #36825#20010#28436#31034#22312#20570#20160#20040
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 2631728
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object FNoteText: TMemo
          Left = 12
          Top = 30
          Width = 300
          Height = 148
          Anchors = [akLeft, akTop, akRight, akBottom]
          BorderStyle = bsNone
          Color = clWhite
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 6316128
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          Lines.Strings = (
            #40664#35748#36830#30340#26159#26412#31383#21475#20869#32622#30340#26381#21153#22120#65292#25152#20197#26426#22120#19978#27809#26377#21035#30340' broker '#20063#33021#23436#25972#28436#31034#12290
            #21246#19978'"'#22806#37096' Broker"'#23601#23436#20840#21478#19968#22238#20107#65306#20869#32622#26381#21153#22120#31435#21051#20572#25481#65292#23458#25143#31471#25913#25104#36830#20320#22635#30340#22320#22336#21644#31471#21475#8212#8212
            #20363#22914#20808#25226' 1101 '#37027#20010' broker demo '#36215#22312' 1883'#65292#20877#22238#36825#37324#22635' 127.0.0.1:1883'#65292#20004#20010#31383#21475#23601#20018#36215#26469#20102#12290
            ''
            #35746#38405' demo/1102/# '#20197#21518#65292#22312#20013#38388#21457#24067#20219#20309' demo/1102/ '#24320#22836#30340#20027#39064#65292#21491#20391#28040#24687#34920#37117#20250#20986#29616#19968#34892#65306
            '  - QoS 0'#65306#21482#21457#19968#27425#65292#19981#30830#35748
            '  - QoS 1'#65306#33267#23569#19968#27425#65292#26377' PUBACK'
            '  - QoS 2'#65306#24688#22909#19968#27425#65292#22235#27493#25569#25163
            ''
            #21246#36873' retain '#21457#24067#21518#20877#36864#35746#12289#37325#26032#35746#38405#65292#20250#31435#21051#25910#21040#37027#26465#20445#30041#28040#24687#12290
            #21462#28040' CleanStart '#24182#37325#36830#65292#21487#20197#35266#23519#26381#21153#22120#20026#21516#19968#20010' ClientID '#20445#30041#30340#20250#35805#12290
            ''
            #21327#35758#19979#25289#26694#20915#23450' CONNECT '#37324#20889#30340#26159' MQIsdp/3'#12289'MQTT/4 '#36824#26159' MQTT/5'#65288#24102#23646#24615#65289#12290
            #20869#32622#26381#21153#22120#19977#32773#37117#25910#65292#25152#20197#20999#25442#21327#35758#12289#37325#36830#12289#20877#21457#24067#65292#26159#26368#30452#25509#30340#29256#26412#23545#29031#65306'3.1/3.1.1 '#30475#19981#21040#23646#24615#65292'5.0 '#25165#26377#12290
          )
          ParentFont = False
          ReadOnly = True
          ScrollBars = ssVertical
          TabStop = False
          WordWrap = True
        end
      end
    end
    object FC2: TPanel
      Left = 340
      Top = 0
      Width = 430
      Height = 502
      Align = alLeft
      BevelOuter = bvNone
      Color = 16119544
      ParentBackground = False
      object FCardPub: TPanel
        Left = 8
        Top = 8
        Width = 414
        Height = 212
        Align = alTop
        AlignWithMargins = True
        BevelOuter = bvNone
        Color = clWhite
        Margins.Left = 8
        Margins.Top = 8
        Margins.Right = 8
        Margins.Bottom = 0
        ParentBackground = False
        object FPubTitle: TLabel
          Left = 12
          Top = 8
          Caption = #21457#24067#28040#24687
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 2631728
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object FLabelTopic2: TLabel
          Left = 12
          Top = 36
          Caption = #20027#39064
        end
        object FLabelPayload: TLabel
          Left = 12
          Top = 88
          Caption = #20869#23481
        end
        object FEdPubTopic: TEdit
          Left = 12
          Top = 56
          Width = 390
          Height = 23
          Anchors = [akLeft, akTop, akRight]
          Text = 'demo/1102/echo'
        end
        object FEdPubPayload: TEdit
          Left = 12
          Top = 108
          Width = 390
          Height = 23
          Anchors = [akLeft, akTop, akRight]
          Text = 'hello from 1102'
        end
        object FCbPubQoS: TComboBox
          Left = 12
          Top = 142
          Width = 130
          Height = 24
          Style = csDropDownList
          ItemIndex = 1
          Items.Strings = (
            'QoS 0'
            'QoS 1'
            'QoS 2')
        end
        object FCbRetain: TCheckBox
          Left = 150
          Top = 144
          Width = 90
          Height = 20
          Caption = 'retain'
        end
        object FCbAutoPub: TCheckBox
          Left = 246
          Top = 144
          Width = 140
          Height = 20
          Caption = #27599#31186#33258#21160#21457#24067
        end
        object FBtnPublish: TButton
          Left = 12
          Top = 172
          Width = 120
          Height = 28
          Caption = #21457#24067
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
          OnClick = BtnPublishClick
        end
      end
      object FCardSub: TPanel
        Left = 8
        Top = 228
        Width = 414
        Height = 266
        Align = alClient
        AlignWithMargins = True
        BevelOuter = bvNone
        Color = clWhite
        Margins.Left = 8
        Margins.Top = 8
        Margins.Right = 8
        Margins.Bottom = 8
        ParentBackground = False
        object FCardSubTitle: TLabel
          Left = 12
          Top = 8
          Caption = #35746#38405#31649#29702
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 2631728
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object FLabelFilter: TLabel
          Left = 12
          Top = 36
          Caption = #36807#28388#22120
        end
        object FEdSubFilter: TEdit
          Left = 12
          Top = 56
          Width = 240
          Height = 23
          Anchors = [akLeft, akTop, akRight]
          Text = 'demo/1102/#'
        end
        object FCbSubQoS: TComboBox
          Left = 260
          Top = 56
          Width = 90
          Height = 24
          Anchors = [akTop, akRight]
          Style = csDropDownList
          ItemIndex = 1
          Items.Strings = (
            'QoS 0'
            'QoS 1'
            'QoS 2')
        end
        object FBtnSubscribe: TButton
          Left = 12
          Top = 88
          Width = 100
          Height = 26
          Caption = #35746#38405
          OnClick = BtnSubscribeClick
        end
        object FBtnUnsubscribe: TButton
          Left = 120
          Top = 88
          Width = 100
          Height = 26
          Caption = #36864#35746#36873#20013
          OnClick = BtnUnsubscribeClick
        end
        object FLbSubs: TListBox
          Left = 12
          Top = 122
          Width = 390
          Height = 102
          Anchors = [akLeft, akTop, akRight, akBottom]
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -12
          Font.Name = 'Consolas'
          Font.Style = []
          ItemHeight = 16
          ParentFont = False
        end
      end
    end
    object FC3: TPanel
      Left = 770
      Top = 0
      Width = 510
      Height = 502
      Align = alClient
      BevelOuter = bvNone
      Color = 16119544
      ParentBackground = False
      object FCardMsg: TPanel
        Left = 8
        Top = 8
        Width = 494
        Height = 486
        Align = alClient
        AlignWithMargins = True
        BevelOuter = bvNone
        Color = clWhite
        Margins.Left = 8
        Margins.Top = 8
        Margins.Right = 8
        Margins.Bottom = 8
        ParentBackground = False
        object FMsgTitle: TLabel
          Left = 12
          Top = 8
          Caption = #25910#21040#30340#28040#24687#65288#26368#26032#22312#39030#37096#65289
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 2631728
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object FGrid: TStringGrid
          Left = 12
          Top = 34
          Width = 470
          Height = 410
          Anchors = [akLeft, akTop, akRight, akBottom]
          ColCount = 5
          DefaultRowHeight = 22
          FixedCols = 0
          RowCount = 2
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -12
          Font.Name = 'Consolas'
          Font.Style = []
          Options = [goVertLine, goHorzLine, goRowSelect, goColSizing]
          ParentFont = False
          ScrollBars = ssBoth
          TabOrder = 0
          ColWidths = (
            90
            150
            50
            58
            120)
        end
      end
    end
  end
  object FTimer: TTimer
    Interval = 250
    OnTimer = TimerTick
    Left = 32
    Top = 24
  end
end
