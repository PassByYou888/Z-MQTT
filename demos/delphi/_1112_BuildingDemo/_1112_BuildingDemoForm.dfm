object FormBldg: TFormBldg
  Left = 60
  Top = 40
  Caption = 'MQTT 1112 - Building Energy Multi-Tenant'
  ClientHeight = 760
  ClientWidth = 1180
  Color = 15790320
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Segoe UI'
  Font.Style = []
  Constraints.MinHeight = 760
  Constraints.MinWidth = 1180
  Position = poDesigned
  OnClose = FormClose
  OnCreate = FormCreate
  OnShow = FormShow
  OnResize = DoResize
  object pnlHead: TPanel
    Left = 0
    Top = 0
    Width = 1180
    Height = 84
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 18
      Top = 8
      Width = 380
      Height = 37
      Caption = 'Z.MQTT 楼宇能耗多租户台'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -27
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblSub: TLabel
      Left = 20
      Top = 50
      Width = 660
      Height = 21
      Caption = '场景：主题树隔离租户 → 共享订阅分摊计费 → retain 月结 → QoS0 对照'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 7105644
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object lblProto: TLabel
      Left = 918
      Top = 30
      Width = 72
      Height = 21
      Anchors = [akTop, akRight]
      Caption = '协议版本'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 7105644
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object cbProto: TComboBox
      Left = 996
      Top = 26
      Width = 164
      Height = 29
      Anchors = [akTop, akRight]
      Style = csDropDownList
      TabOrder = 0
    end
  end
  object pnlStats: TPanel
    Left = 0
    Top = 84
    Width = 1180
    Height = 78
    Align = alTop
    BevelOuter = bvNone
    Color = 15790320
    ParentBackground = False
    TabOrder = 1
    object pnlS1: TPanel
      Left = 18
      Top = 4
      Width = 250
      Height = 68
      BevelOuter = bvNone
      Color = 15790320
      ParentBackground = False
      TabOrder = 0
      object lblC1: TLabel
        Left = 0
        Top = 0
        Width = 80
        Height = 21
        Caption = '全场帧数'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 7105644
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object lblV1: TLabel
        Left = 0
        Top = 24
        Width = 40
        Height = 32
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -24
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object pnlS2: TPanel
      Left = 288
      Top = 4
      Width = 250
      Height = 68
      BevelOuter = bvNone
      Color = 15790320
      ParentBackground = False
      TabOrder = 1
      object lblC2: TLabel
        Left = 0
        Top = 0
        Width = 80
        Height = 21
        Caption = '租户 1 帧'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 7105644
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object lblV2: TLabel
        Left = 0
        Top = 24
        Width = 40
        Height = 32
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -24
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object pnlS3: TPanel
      Left = 558
      Top = 4
      Width = 250
      Height = 68
      BevelOuter = bvNone
      Color = 15790320
      ParentBackground = False
      TabOrder = 2
      object lblC3: TLabel
        Left = 0
        Top = 0
        Width = 100
        Height = 21
        Caption = '计费帧'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 7105644
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object lblV3: TLabel
        Left = 0
        Top = 24
        Width = 40
        Height = 32
        Caption = '0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -24
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object pnlS4: TPanel
      Left = 828
      Top = 4
      Width = 250
      Height = 68
      BevelOuter = bvNone
      Color = 15790320
      ParentBackground = False
      TabOrder = 3
      object lblC4: TLabel
        Left = 0
        Top = 0
        Width = 80
        Height = 21
        Caption = 'QoS0 丢帧'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 7105644
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object lblV4: TLabel
        Left = 0
        Top = 24
        Width = 40
        Height = 32
        Caption = '-'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -24
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
  end
  object pnlBottom: TPanel
    Left = 0
    Top = 700
    Width = 1180
    Height = 60
    Align = alBottom
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 2
    object btnRun: TButton
      Left = 18
      Top = 12
      Width = 150
      Height = 36
      Caption = '一键跑完四步'
      TabOrder = 0
      OnClick = BtnRunClick
    end
    object btnReset: TButton
      Left = 178
      Top = 12
      Width = 110
      Height = 36
      Caption = '重置'
      TabOrder = 1
      OnClick = BtnResetClick
    end
    object btnStart: TButton
      Left = 300
      Top = 12
      Width = 120
      Height = 36
      Caption = '启动服务器'
      TabOrder = 2
      OnClick = BtnStartClick
    end
    object btnStop: TButton
      Left = 430
      Top = 12
      Width = 90
      Height = 36
      Caption = '停止'
      TabOrder = 3
      OnClick = BtnStopClick
    end
    object shpLight: TShape
      Left = 540
      Top = 24
      Width = 14
      Height = 14
      Brush.Color = 12434877
      Shape = stCircle
    end
    object lblState: TLabel
      Left = 562
      Top = 20
      Width = 60
      Height = 21
      Caption = '未启动'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6316128
      Font.Height = -16
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlBody: TPanel
    Left = 0
    Top = 162
    Width = 1180
    Height = 538
    Align = alClient
    BevelOuter = bvNone
    Color = 15790320
    ParentBackground = False
    TabOrder = 3
    object pnlLeft: TPanel
      Left = 14
      Top = 8
      Width = 300
      Height = 522
      Anchors = [akLeft, akTop, akBottom]
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      TabOrder = 0
      object lblScene: TLabel
        Left = 14
        Top = 10
        Width = 96
        Height = 21
        Caption = '场景说明'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblParam: TLabel
        Left = 14
        Top = 366
        Width = 90
        Height = 21
        Caption = '租户数量'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 7105644
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object lblHint: TLabel
        Left = 14
        Top = 438
        Width = 272
        Height = 72
        Anchors = [akLeft, akTop, akRight]
        Caption = '主题树 bldg/<租户>/… 本身就是权限边界；计费端用共享订阅横向扩容且不重复计费。'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 4210752
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        WordWrap = True
      end
      object mmoScene: TMemo
        Left = 14
        Top = 38
        Width = 272
        Height = 316
        Anchors = [akLeft, akTop, akRight]
        BorderStyle = bsNone
        Color = clWhite
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 4210752
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        Lines.Strings = (
          '楼宇/园区运营：一栋楼分层租给不同租户，能耗数据是商业机密；计费端要能横向扩容。'
          ''
          '1 个内置 broker 与多个真实客户端验证：'
          '  1) 物业订阅 bldg/# 看全场，租户只看 bldg/1/#'
          '  2) 两个计费 worker 共享 $share 订阅，逐帧分摊不重复计费'
          '  3) 月结汇总用 retain，后登录的经理立即读到'
          '  4) 断链期间 QoS0 负荷丢失，QoS1 结算帧排队补传')
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssVertical
        TabOrder = 0
      end
      object edParam: TEdit
        Left = 14
        Top = 392
        Width = 120
        Height = 29
        TabOrder = 1
        Text = '2'
      end
      object chkPersist: TCheckBox
        Left = 150
        Top = 396
        Width = 138
        Height = 23
        Caption = 'QoS1 + 会话保留'
        Checked = True
        TabOrder = 2
      end
    end
    object pnlRight: TPanel
      Left = 322
      Top = 8
      Width = 844
      Height = 522
      Anchors = [akLeft, akTop, akRight, akBottom]
      BevelOuter = bvNone
      Color = 15790320
      ParentBackground = False
      TabOrder = 1
      object pnlGrid: TPanel
        Left = 0
        Top = 0
        Width = 844
        Height = 300
        Align = alTop
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        TabOrder = 0
        object lblGrid: TLabel
          Left = 14
          Top = 8
          Width = 96
          Height = 21
          Caption = '四步结果'
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object grid: TStringGrid
          Left = 14
          Top = 38
          Width = 816
          Height = 250
          Anchors = [akLeft, akTop, akRight, akBottom]
          Color = clWhite
          ColCount = 3
          DefaultColWidth = 120
          DefaultRowHeight = 44
          FixedColor = 15790320
          Options = [goRowSelect, goColSizing, goVertLine, goHorzLine]
          OnDrawCell = GridDrawCell
          RowCount = 5
          TabOrder = 0
        end
      end
      object pnlLog: TPanel
        Left = 0
        Top = 310
        Width = 844
        Height = 212
        Anchors = [akLeft, akTop, akRight, akBottom]
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        TabOrder = 1
        object lblLog: TLabel
          Left = 14
          Top = 8
          Width = 48
          Height = 21
          Caption = '日志'
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object mmoLog: TMemo
          Left = 14
          Top = 36
          Width = 816
          Height = 168
          Anchors = [akLeft, akTop, akRight, akBottom]
          Color = 16448250
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 4210752
          Font.Height = -14
          Font.Name = 'Consolas'
          Font.Style = []
          ParentFont = False
          ReadOnly = True
          ScrollBars = ssVertical
          TabOrder = 0
          WordWrap = True
        end
      end
    end
  end
end
