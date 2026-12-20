object FormBroker: TFormBroker
  Left = 0
  Top = 0
  Caption = 'MQTT 1101 - '#20869#23884#28040#24687#26381#21153#22120' + '#26412#26426#21457#24067'/'#35746#38405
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
      Caption = 'Z.MQTT '#20869#23884' Broker '#28436#31034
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
      Caption = 'Broker '#21516#26102#20860#23481' MQTT 3.1 / 3.1.1 / 5.0'#65306#19978#26041#8220#21327#35758#8221#21482#20915#23450#26412#28436#31034#26032#24314#23458#25143#31471#35828#21738#20010#29256#26412#65292#21487#22312#21516#19968#21488#26381#21153#22120#19978#28151#36305
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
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
    object FLabelHost: TLabel
      Left = 20
      Top = 17
      Caption = #30417#21548#22320#22336
    end
    object FLabelPort: TLabel
      Left = 202
      Top = 17
      Caption = #31471#21475
    end
    object FLabelWorkers: TLabel
      Left = 310
      Top = 17
      Caption = 'worker'
    end
    object FLabelProto: TLabel
      Left = 412
      Top = 17
      Caption = #21327#35758
    end
    object FEdHost: TEdit
      Left = 80
      Top = 13
      Width = 110
      Height = 23
      Text = '127.0.0.1'
    end
    object FEdPort: TEdit
      Left = 234
      Top = 13
      Width = 64
      Height = 23
      Hint = '0 = '#30001#31995#32479#25361#36873#31354#38386#31471#21475
      ParentShowHint = False
      ShowHint = True
      Text = '1883'
    end
    object FEdWorkers: TEdit
      Left = 362
      Top = 13
      Width = 44
      Height = 23
      Text = '4'
    end
    object FCbProto: TComboBox
      Left = 444
      Top = 13
      Width = 130
      Height = 24
      Hint = 'MQIsdp/3 '#183' MQTT/4 '#183' MQTT/5'#65288#24102#23646#24615#65289#65307#21482#24433#21709#20043#21518#26032#24314#30340#23458#25143#31471#65292'Broker '#21516#26102#20860#23481#19977#20010#29256#26412
      ParentShowHint = False
      ShowHint = True
      Style = csDropDownList
      ItemIndex = 2
      Items.Strings = (
        'MQTT 3.1'
        'MQTT 3.1.1'
        'MQTT 5.0')
    end
    object FBtnStart: TButton
      Left = 582
      Top = 11
      Width = 96
      Height = 28
      Caption = #21551#21160#26381#21153#22120
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      OnClick = BtnStartClick
    end
    object FBtnStop: TButton
      Left = 686
      Top = 11
      Width = 70
      Height = 28
      Caption = #20572#27490
      Enabled = False
      OnClick = BtnStopClick
    end
    object FStatusLight: TShape
      Left = 766
      Top = 19
      Width = 12
      Height = 12
      Brush.Color = 12434877
      Pen.Color = 9474192
      Shape = stCircle
    end
    object FStatusText: TLabel
      Left = 786
      Top = 17
      Caption = #26410#21551#21160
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
        Value = 16.666666666666660000
      end
      item
        Value = 16.666666666666660000
      end
      item
        Value = 16.666666666666660000
      end
      item
        Value = 16.666666666666660000
      end
      item
        Value = 16.666666666666660000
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
      Left = 0
      Top = 0
      Width = 213
      Height = 84
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCaption0: TLabel
        Left = 18
        Top = 14
        Caption = #22312#32447#23458#25143#31471
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatValue0: TLabel
        Left = 18
        Top = 34
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 2105376
        Font.Height = -21
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell1: TPanel
      Left = 213
      Top = 0
      Width = 213
      Height = 84
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCaption1: TLabel
        Left = 18
        Top = 14
        Caption = #20250#35805#25968
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatValue1: TLabel
        Left = 18
        Top = 34
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 2105376
        Font.Height = -21
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell2: TPanel
      Left = 426
      Top = 0
      Width = 213
      Height = 84
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCaption2: TLabel
        Left = 18
        Top = 14
        Caption = #25910#21040#25253#25991
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatValue2: TLabel
        Left = 18
        Top = 34
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 2105376
        Font.Height = -21
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell3: TPanel
      Left = 639
      Top = 0
      Width = 213
      Height = 84
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCaption3: TLabel
        Left = 18
        Top = 14
        Caption = #25237#36882#25253#25991
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatValue3: TLabel
        Left = 18
        Top = 34
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 2105376
        Font.Height = -21
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell4: TPanel
      Left = 852
      Top = 0
      Width = 213
      Height = 84
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCaption4: TLabel
        Left = 18
        Top = 14
        Caption = #20002#24323
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatValue4: TLabel
        Left = 18
        Top = 34
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 2105376
        Font.Height = -21
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object FStatCell5: TPanel
      Left = 1065
      Top = 0
      Width = 215
      Height = 84
      Align = alNone
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FStatCaption5: TLabel
        Left = 18
        Top = 14
        Caption = #20445#30041#28040#24687
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 6842472
        Font.Height = -12
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object FStatValue5: TLabel
        Left = 18
        Top = 34
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 2105376
        Font.Height = -21
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
  end
  object FLogPanel: TPanel
    Left = 0
    Top = 592
    Width = 1280
    Height = 208
    Align = alBottom
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    object FLogCaption: TLabel
      Left = 0
      Top = 0
      Width = 1280
      Height = 24
      Align = alTop
      Caption = '  '#23454#26102#26085#24535
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 3158064
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object FLog: TMemo
      Left = 0
      Top = 24
      Width = 1280
      Height = 184
      Align = alClient
      BorderStyle = bsNone
      Color = 16579836
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 2105376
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
    Top = 200
    Width = 1280
    Height = 392
    Align = alClient
    BevelOuter = bvNone
    ParentBackground = False
    object FLeft: TPanel
      Left = 0
      Top = 0
      Width = 620
      Height = 392
      Align = alLeft
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FGridHintBar: TPanel
        Left = 0
        Top = 0
        Width = 620
        Height = 30
        Align = alTop
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        object FGridHint: TLabel
          Left = 12
          Top = 7
          Caption = #26412#28436#31034#21019#24314#30340#23458#25143#31471#65288#25353#38062#22686#21024#65289#65307#22806#37096#36830#36827#26469#30340#23458#25143#31471#25490#22312#26368#21518#65292#21327#35758#26174#31034#20026' ?'
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
      end
      object FBtnRow: TPanel
        Left = 0
        Top = 348
        Width = 620
        Height = 44
        Align = alBottom
        BevelOuter = bvNone
        Color = 16119544
        ParentBackground = False
        object FBtnAddSub: TButton
          Left = 12
          Top = 8
          Width = 120
          Height = 28
          Caption = #28155#21152#35746#38405#32773
          Enabled = False
          OnClick = BtnAddSubClick
        end
        object FBtnAddPub: TButton
          Left = 140
          Top = 8
          Width = 120
          Height = 28
          Caption = #28155#21152#23458#25143#31471
          Enabled = False
          OnClick = BtnAddPubClick
        end
        object FBtnDropAll: TButton
          Left = 268
          Top = 8
          Width = 110
          Height = 28
          Caption = #20840#37096#26029#24320
          Enabled = False
          OnClick = BtnDropAllClick
        end
      end
      object FGrid: TStringGrid
        Left = 0
        Top = 30
        Width = 620
        Height = 322
        Align = alClient
        Color = clWhite
        ColCount = 7
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -12
        Font.Name = 'Consolas'
        Font.Style = []
        Options = [goVertLine, goHorzLine, goRowSelect, goColSizing]
        ParentFont = False
        ScrollBars = ssVertical
        TabOrder = 0
        ColWidths = (
          132
          66
          140
          50
          40
          84
          92)
      end
    end
    object FRight: TPanel
      Left = 620
      Top = 0
      Width = 660
      Height = 392
      Align = alClient
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      object FRuleRow0: TPanel
        Left = 0
        Top = 0
        Width = 660
        Height = 52
        Align = alTop
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        object FLabelTopic: TLabel
          Left = 0
          Top = 6
          Caption = #21457#24067#30446#26631#20027#39064
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 5263440
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
        end
        object FEdTopic: TEdit
          Left = 0
          Top = 24
          Width = 640
          Height = 23
          Anchors = [akLeft, akTop, akRight]
          Text = 'demo/1101/hello'
        end
      end
      object FRuleRow1: TPanel
        Left = 0
        Top = 52
        Width = 660
        Height = 52
        Align = alTop
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        object FLabelPayload: TLabel
          Left = 0
          Top = 6
          Caption = #28040#24687#20869#23481#65288'UTF-8 '#25991#26412#65289
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 5263440
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
        end
        object FEdPayload: TEdit
          Left = 0
          Top = 24
          Width = 640
          Height = 23
          Anchors = [akLeft, akTop, akRight]
          Text = 'hello from the 1101 demo'
        end
      end
      object FRuleRow2: TPanel
        Left = 0
        Top = 104
        Width = 660
        Height = 52
        Align = alTop
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        object FLabelQoS: TLabel
          Left = 0
          Top = 6
          Caption = #26381#21153#36136#37327#19982#20445#30041#26631#24535
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 5263440
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
        end
        object FCbQoS: TComboBox
          Left = 0
          Top = 24
          Width = 140
          Height = 24
          Style = csDropDownList
          ItemIndex = 1
          Items.Strings = (
            'QoS 0 - '#26368#22810#19968#27425
            'QoS 1 - '#33267#23569#19968#27425
            'QoS 2 - '#24688#22909#19968#27425)
        end
        object FCbRetain: TCheckBox
          Left = 156
          Top = 26
          Width = 150
          Height = 20
          Caption = #20445#30041#28040#24687#65288'retain'#65289
        end
        object FCbAuto: TCheckBox
          Left = 310
          Top = 26
          Width = 110
          Height = 20
          Caption = #27599#31186#33258#21160#21457#24067
        end
      end
      object FRuleRow3: TPanel
        Left = 0
        Top = 156
        Width = 660
        Height = 52
        Align = alTop
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        object FBtnPublish: TButton
          Left = 0
          Top = 11
          Width = 130
          Height = 30
          Caption = #21457#24067#19968#26465
          Enabled = False
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
          OnClick = BtnPublishClick
        end
      end
      object FHintBox: TScrollBox
        Left = 0
        Top = 208
        Width = 660
        Height = 184
        Align = alClient
        BevelInner = bvNone
        BevelOuter = bvNone
        BorderStyle = bsNone
        Color = clWhite
        ParentBackground = False
        TabOrder = 4
        object FHint: TMemo
          Left = 0
          Top = 0
          Width = 645
          Height = 184
          Align = alClient
          BorderStyle = bsNone
          Color = clWhite
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 6842472
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          Lines.Strings = (
            #35797#35797#36825#20123#65306
            '  - '#21327#35758#36873' 3.1'#65292#21152#19968#20010#35746#38405#32773#65306#26085#24535#37324#20250#30475#21040' MQIsdp/3 '#30340' CONNECT'
            '  - '#20877#20999#21040' 5.0 '#21152#19968#20010#35746#38405#32773#65306#20004#26465#36830#25509#22312#21516#19968' Broker '#19978#24182#23384#65292#20114#19981#24433#21709
            '  - 5.0 '#25165#26377#23646#24615#22359#65288#23646#24615#38271#24230#12289'user property'#12289'reason code'#65289#65307'3.1/3.1.1 '#26080#23646#24615
            '  - '#34920#26684#8220'QoS'#8221#21015#26469#33258' SUBACK'#65292#26159' Broker '#23454#38469#25480#20104#30340#20540#65292#21487#33021#20302#20110#35831#27714#20540
            '  - '#21246#36873' retain '#21518#21457#24067#65292#20877#26032#24314#35746#38405#32773#65292#20250#31435#21051#25910#21040#26368#21518#19968#26465#20445#30041#28040#24687
            ''
            #32479#35745#26465#20013#8220#25910#21040#25253#25991#8221#26159#23454#38469#35299#26512#30340' MQTT '#25253#25991#25968#65292#8220#25237#36882#25253#25991#8221#26159#26381#21153#22120#21457#20986#30340#25253#25991#25968#12290
          )
          ParentFont = False
          ReadOnly = True
          ScrollBars = ssVertical
          TabStop = False
          WordWrap = True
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
