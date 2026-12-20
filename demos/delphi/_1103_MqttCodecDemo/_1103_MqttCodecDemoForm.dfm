object FormCodec: TFormCodec
  Left = 0
  Top = 0
  Caption = 'MQTT 1103 - '#32534#35299#30721#23454#39564#21488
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
      Caption = 'Z.MQTT '#32534#35299#30721#23454#39564#21488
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
      Caption = #36873#31867#22411#12289#22635#23383#27573#12289#25353'"'#32534#30721'"'#30475#19978#32447#23383#33410#65307#25913#21313#20845#36827#21046#20877#25353'"'#35299#26512'"'#30475#22238#35835#23383#27573#65307'"'#20840#37096#24448#36820#26657#39564'"'#25226' 14 '#31181#25253#25991#21508#36305#19968#36941' encode->decode->re-encode'#12290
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
    object FCapType: TLabel
      Left = 20
      Top = 16
      Caption = #25253#25991#31867#22411
    end
    object FCapVersion: TLabel
      Left = 244
      Top = 16
      Caption = #21327#35758#29256#26412
    end
    object FCapQoS: TLabel
      Left = 444
      Top = 16
      Caption = 'QoS'
    end
    object FCbType: TComboBox
      Left = 88
      Top = 12
      Width = 140
      Height = 24
      Style = csDropDownList
      ItemIndex = 2
      Items.Strings = (
        'CONNECT'
        'CONNACK'
        'PUBLISH'
        'PUBACK'
        'PUBREC'
        'PUBREL'
        'PUBCOMP'
        'SUBSCRIBE'
        'SUBACK'
        'UNSUBSCRIBE'
        'UNSUBACK'
        'PINGREQ'
        'PINGRESP'
        'DISCONNECT')
      OnChange = TypeChanged
    end
    object FCbVersion: TComboBox
      Left = 310
      Top = 12
      Width = 120
      Height = 24
      Hint = '3.1 = MQIsdp/3, 3.1.1 = MQTT/4, 5.0 = MQTT/5 + properties'
      ParentShowHint = False
      ShowHint = True
      Style = csDropDownList
      ItemIndex = 1
      Items.Strings = (
        'MQTT 3.1'
        'MQTT 3.1.1'
        'MQTT 5.0')
    end
    object FCbQoS: TComboBox
      Left = 480
      Top = 12
      Width = 90
      Height = 24
      Style = csDropDownList
      ItemIndex = 1
      Items.Strings = (
        'QoS 0'
        'QoS 1'
        'QoS 2')
    end
    object FBtnEncode: TButton
      Left = 586
      Top = 11
      Width = 100
      Height = 28
      Caption = #32534#30721
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      OnClick = BtnEncodeClick
    end
    object FBtnDecode: TButton
      Left = 694
      Top = 11
      Width = 120
      Height = 28
      Caption = #35299#26512#21313#20845#36827#21046
      OnClick = BtnDecodeClick
    end
    object FBtnSuite: TButton
      Left = 822
      Top = 11
      Width = 150
      Height = 28
      Caption = #20840#37096#24448#36820#26657#39564
      OnClick = BtnSuiteClick
    end
  end
  object FBottom: TPanel
    Left = 0
    Top = 604
    Width = 1280
    Height = 196
    Align = alBottom
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    object FBottomCap: TLabel
      Left = 12
      Top = 6
      Caption = #24448#36820#26657#39564#32467#26524
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object FSummary: TLabel
      Left = 140
      Top = 6
      Caption = #65288#23578#26410#36816#34892#65289
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object FSuiteList: TListBox
      Left = 12
      Top = 28
      Width = 1256
      Height = 158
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
  object FBody: TGridPanel
    Left = 0
    Top = 116
    Width = 1280
    Height = 488
    Align = alClient
    BevelOuter = bvNone
    Color = 16119544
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
        Control = FC1
        Row = 0
      end
      item
        Column = 1
        Control = FC2
        Row = 0
      end
      item
        Column = 2
        Control = FC3
        Row = 0
      end>
    ParentBackground = False
    RowCollection = <
      item
        Value = 100.000000000000000000
      end>
    object FC1: TPanel
      Left = 1
      Top = 1
      Width = 425
      Height = 486
      Align = alNone
      BevelOuter = bvNone
      Color = 16119544
      ParentBackground = False
      object FCardFields: TPanel
        Left = 8
        Top = 8
        Width = 409
        Height = 470
        Align = alClient
        AlignWithMargins = True
        BevelOuter = bvNone
        Color = clWhite
        Margins.Left = 8
        Margins.Top = 8
        Margins.Right = 8
        Margins.Bottom = 8
        ParentBackground = False
        object FFieldsTitle: TLabel
          Left = 12
          Top = 8
          Caption = #25253#25991#23383#27573
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 2631728
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object FLbClientID: TLabel
          Left = 12
          Top = 38
          Caption = 'ClientID'
        end
        object FLbTopic: TLabel
          Left = 12
          Top = 90
          Caption = #20027#39064
        end
        object FLbPayload: TLabel
          Left = 12
          Top = 142
          Caption = #20869#23481
        end
        object FLbFilter: TLabel
          Left = 12
          Top = 194
          Caption = #35746#38405#36807#28388#22120
        end
        object FLbPacketID: TLabel
          Left = 12
          Top = 246
          Caption = #25253#25991' ID'
        end
        object FLbReason: TLabel
          Left = 100
          Top = 246
          Caption = #36820#22238#30721
        end
        object FLbKeepAlive: TLabel
          Left = 180
          Top = 246
          Caption = 'KeepAlive'
        end
        object FEdClientID: TEdit
          Left = 12
          Top = 58
          Width = 385
          Height = 23
          Anchors = [akLeft, akTop, akRight]
          Text = 'demo-codec-client'
        end
        object FEdTopic: TEdit
          Left = 12
          Top = 110
          Width = 385
          Height = 23
          Anchors = [akLeft, akTop, akRight]
          Text = 'demo/1103/topic'
        end
        object FEdPayload: TEdit
          Left = 12
          Top = 162
          Width = 385
          Height = 23
          Anchors = [akLeft, akTop, akRight]
          Text = 'payload text'
        end
        object FEdFilter: TEdit
          Left = 12
          Top = 214
          Width = 385
          Height = 23
          Anchors = [akLeft, akTop, akRight]
          Text = 'demo/#'
        end
        object FEdPacketID: TEdit
          Left = 12
          Top = 266
          Width = 80
          Height = 23
          Text = '7'
        end
        object FEdReason: TEdit
          Left = 100
          Top = 266
          Width = 60
          Height = 23
          Text = '0'
        end
        object FEdKeepAlive: TEdit
          Left = 180
          Top = 266
          Width = 60
          Height = 23
          Text = '60'
        end
      end
    end
    object FC2: TPanel
      Left = 427
      Top = 1
      Width = 425
      Height = 486
      Align = alNone
      BevelOuter = bvNone
      Color = 16119544
      ParentBackground = False
      object FCardHex: TPanel
        Left = 8
        Top = 8
        Width = 409
        Height = 470
        Align = alClient
        AlignWithMargins = True
        BevelOuter = bvNone
        Color = clWhite
        Margins.Left = 8
        Margins.Top = 8
        Margins.Right = 8
        Margins.Bottom = 8
        ParentBackground = False
        object FHexTitle: TLabel
          Left = 12
          Top = 8
          Caption = #19978#32447#23383#33410#65288#21313#20845#36827#21046#65289
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 2631728
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object FHexHint: TLabel
          Left = 12
          Top = 448
          Anchors = [akLeft, akBottom]
          Caption = #21487#30452#25509#25913#36825#37324#30340#23383#33410#65292#20877#25353'"'#35299#26512#21313#20845#36827#21046'"'#22238#35835#23383#27573#12290
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 6316128
          Font.Height = -11
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
        end
        object FHex: TMemo
          Left = 12
          Top = 32
          Width = 385
          Height = 408
          Anchors = [akLeft, akTop, akRight, akBottom]
          Color = 16579836
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -12
          Font.Name = 'Consolas'
          Font.Style = []
          ParentFont = False
          ScrollBars = ssBoth
          WordWrap = False
        end
      end
    end
    object FC3: TPanel
      Left = 853
      Top = 1
      Width = 426
      Height = 486
      Align = alNone
      BevelOuter = bvNone
      Color = 16119544
      ParentBackground = False
      object FCardParsed: TPanel
        Left = 8
        Top = 8
        Width = 410
        Height = 470
        Align = alClient
        AlignWithMargins = True
        BevelOuter = bvNone
        Color = clWhite
        Margins.Left = 8
        Margins.Top = 8
        Margins.Right = 8
        Margins.Bottom = 8
        ParentBackground = False
        object FParsedTitle: TLabel
          Left = 12
          Top = 8
          Caption = #35299#26512#32467#26524
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 2631728
          Font.Height = -12
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object FParsed: TMemo
          Left = 12
          Top = 32
          Width = 386
          Height = 426
          Anchors = [akLeft, akTop, akRight, akBottom]
          BorderStyle = bsNone
          Color = clWhite
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -12
          Font.Name = 'Consolas'
          Font.Style = []
          ParentFont = False
          ReadOnly = True
          ScrollBars = ssVertical
          WordWrap = True
        end
      end
    end
  end
  object FTimer: TTimer
    Interval = 200
    OnTimer = TimerTick
    Left = 32
    Top = 24
  end
end
