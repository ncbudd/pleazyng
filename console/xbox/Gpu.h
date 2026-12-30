// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside embedded. Each decoder owns a private device and an immediate
// context. Sample requests hold Decoder::guard while submitting and reading back.
struct Compute {
    struct Input {
        com_ptr<ID3D11Buffer> buffer;
        com_ptr<ID3D11ShaderResourceView> view;
    };
    Input base,extra,parameters,transfer;
    com_ptr<ID3D11Device> device;
    com_ptr<ID3D11DeviceContext> context;
    com_ptr<ID3D11ComputeShader> shader;
    com_ptr<ID3D11Buffer> target,readback;
    com_ptr<ID3D11UnorderedAccessView> output;
    unsigned width{},height{};
    bool sdr{};
    static constexpr unsigned tableSize=32+3*3264+1;
    void allocate(Input &input,UINT count,DXGI_FORMAT format,const float *data=nullptr) {
        D3D11_BUFFER_DESC d{};
        d.ByteWidth=count*(format==DXGI_FORMAT_R16_UINT?2:4);
        d.Usage=data?D3D11_USAGE_IMMUTABLE:D3D11_USAGE_DYNAMIC;
        d.BindFlags=D3D11_BIND_SHADER_RESOURCE;
        d.CPUAccessFlags=data?0:D3D11_CPU_ACCESS_WRITE;
        D3D11_SUBRESOURCE_DATA src{data,0,0};
        check_hresult(device->CreateBuffer(&d,data?&src:nullptr,input.buffer.put()));
        D3D11_SHADER_RESOURCE_VIEW_DESC view{};
        view.Format=format;view.ViewDimension=D3D11_SRV_DIMENSION_BUFFER;
        view.Buffer.NumElements=count;
        check_hresult(device->CreateShaderResourceView(input.buffer.get(),&view,input.view.put()));
    }
    void init(unsigned w,unsigned h,D3D_DRIVER_TYPE driver=D3D_DRIVER_TYPE_HARDWARE,bool toneMap=false) {
        sdr=toneMap;
        require(w&&h&&!(w&1)&&!(h&1)&&w<=3840&&h<=2160);
        width=w;height=h;
        D3D_FEATURE_LEVEL level=D3D_FEATURE_LEVEL_11_0;
        check_hresult(D3D11CreateDevice(nullptr,driver,nullptr,0,&level,1,D3D11_SDK_VERSION,
                                       device.put(),nullptr,context.put()));
        check_hresult(device->CreateComputeShader(plzCompose,sizeof plzCompose,nullptr,shader.put()));
        auto samples=w*h*3/2;
        allocate(base,samples,DXGI_FORMAT_R16_UINT);
        allocate(extra,samples,DXGI_FORMAT_R16_UINT);
        allocate(parameters,tableSize,DXGI_FORMAT_R32_FLOAT);
        auto const& tf=PQTransform::lookup();
        std::vector<float> table(tf.decode,tf.decode+4097);
        table.insert(table.end(),tf.encode,tf.encode+65537);
        if(sdr) {
            auto const& tone=PQTransform::sdrLookup();
            table.insert(table.end(),tone.gain,tone.gain+65537);
            table.insert(table.end(),tone.gamma,tone.gamma+65537);
        }
        allocate(transfer,unsigned(table.size()),DXGI_FORMAT_R32_FLOAT,table.data());
        D3D11_BUFFER_DESC d{};
        d.ByteWidth=samples*(sdr?1:2);d.Usage=D3D11_USAGE_DEFAULT;
        d.BindFlags=D3D11_BIND_UNORDERED_ACCESS;
        check_hresult(device->CreateBuffer(&d,nullptr,target.put()));
        D3D11_UNORDERED_ACCESS_VIEW_DESC view{};
        view.Format=sdr?DXGI_FORMAT_R8_UINT:DXGI_FORMAT_R16_UINT;view.ViewDimension=D3D11_UAV_DIMENSION_BUFFER;
        view.Buffer.NumElements=samples;
        check_hresult(device->CreateUnorderedAccessView(target.get(),&view,output.put()));
        d.BindFlags=0;d.Usage=D3D11_USAGE_STAGING;d.CPUAccessFlags=D3D11_CPU_ACCESS_READ;
        check_hresult(device->CreateBuffer(&d,nullptr,readback.put()));
    }
    void upload(Input& in,AVFrame *f) {
        D3D11_MAPPED_SUBRESOURCE mem{};
        check_hresult(context->Map(in.buffer.get(),0,D3D11_MAP_WRITE_DISCARD,0,&mem));
        auto out=static_cast<uint16_t*>(mem.pData);
        for(int c=0;c<3;c++){
            int w=c?f->width/2:f->width;
            for(int y=0;y<(c?f->height/2:f->height);y++){
                memcpy(out,plz_row(f,c,y),w*2);out+=w;
            }
        }
        context->Unmap(in.buffer.get(),0);
    }
    void write(AVFrame *b,AVFrame *e,const plz_curve *map,const PQTransform& color,void *dest){
        require(b&&b->width==int(width)&&b->height==int(height)&&plz_fel_pair_valid(b,e?e:b));
        require(map || (sdr && !e));
        upload(base,b);if(e)upload(extra,e);
        D3D11_MAPPED_SUBRESOURCE mem{};
        check_hresult(context->Map(parameters.buffer.get(),0,D3D11_MAP_WRITE_DISCARD,0,&mem));
        auto t=static_cast<float*>(mem.pData);
        memset(t,0,tableSize*sizeof(float));
        memcpy(t,color.input,sizeof color.input);memcpy(t+9,color.linear,sizeof color.linear);
        memcpy(t+18,color.offset,sizeof color.offset);
        t[tableSize-1]=!map?2.f:sdr?1.f:0.f;
        t[29]=float(width);t[30]=float(height);
        if(e) {
            t[27]=float(plz_site_x(b->chroma_location)-2*plz_site_x(e->chroma_location));
            t[28]=float(plz_site_y(b->chroma_location)-2*plz_site_y(e->chroma_location)-1);
            t[31]=width==unsigned(e->width)?1.f:2.f;
        }
        for(int c=0;map && c<3;c++) {
            auto &v=map[c];
            auto row=t+32+3264*c;
            t[21+c]=float(v.low[c]);t[24+c]=float(v.high[c]);
            memcpy(row,v.mapped,1024*sizeof(float));memcpy(row+1024,v.residual,1024*sizeof(float));
            for(int k=0;k<1024;k++)row[2048+k]=float(v.mmr[k]);
            for(int n=0;n<v.curve->num_pivots-1;n++){
                if(v.curve->mapping_idc[n]!=AV_DOVI_MAPPING_MMR)continue;
                for(int j=0;j<v.curve->mmr_order[n];j++)for(int i=0;i<7;i++)
                    row[3072+n*21+j*7+i]=float(v.curve->mmr_coef[n][j][i])*v.denom;
            }
        }
        context->Unmap(parameters.buffer.get(),0);
        ID3D11ShaderResourceView* views[]={base.view.get(),e?extra.view.get():nullptr,parameters.view.get(),transfer.view.get()};
        auto uav=output.get();
        context->CSSetShader(shader.get(),nullptr,0);
        context->CSSetShaderResources(0,4,views);
        context->CSSetUnorderedAccessViews(0,1,&uav,nullptr);
        context->Dispatch((width+15)/16,(height+15)/16,1);
        uav=nullptr;context->CSSetUnorderedAccessViews(0,1,&uav,nullptr);
        ID3D11ShaderResourceView* empty[4]={};
        context->CSSetShaderResources(0,4,empty);
        context->CopyResource(readback.get(),target.get());
        check_hresult(context->Map(readback.get(),0,D3D11_MAP_READ,0,&mem));
        memcpy(dest,mem.pData,size_t(width)*height*3/(sdr?2:1));
        context->Unmap(readback.get(),0);
        check_hresult(device->GetDeviceRemovedReason());
    }
};
